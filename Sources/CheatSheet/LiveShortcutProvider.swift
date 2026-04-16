import ApplicationServices
import Foundation

@MainActor
final class LiveShortcutProvider: ObservableObject {
    @Published private(set) var dynamicGroup: ShortcutGroup?
    @Published private(set) var status: DiscoveryStatus = .idle

    private let cache = ShortcutCacheStore()
    private var refreshTask: Task<Void, Never>?
    private var currentCacheKey: String?
    private var currentProcessIdentifier: pid_t?
    private var lastRefreshAt: Date?
    func refresh(appName: String, bundleIdentifier: String?, processIdentifier: pid_t?) {
        guard let processIdentifier else {
            refreshTask?.cancel()
            dynamicGroup = nil
            status = .idle
            currentCacheKey = nil
            currentProcessIdentifier = nil
            lastRefreshAt = nil
            return
        }

        let cacheKey = Self.cacheKey(appName: appName, bundleIdentifier: bundleIdentifier)
        let isSameTarget = currentCacheKey == cacheKey && currentProcessIdentifier == processIdentifier

        if isSameTarget,
           let lastRefreshAt,
           Date().timeIntervalSince(lastRefreshAt) < 2,
           !status.requiresPermissionPrompt {
            return
        }

        refreshTask?.cancel()
        currentCacheKey = cacheKey
        currentProcessIdentifier = processIdentifier
        lastRefreshAt = Date()

        let hasExistingData = dynamicGroup != nil && isSameTarget

        if let cached = cache.cachedGroup(for: cacheKey) {
            dynamicGroup = cached
            status = .cached(
                "Showing cached shortcuts for \(appName)."
            )
        } else if !hasExistingData {
            dynamicGroup = nil
            status = .loading
        }

        guard AXIsProcessTrusted() else {
            if dynamicGroup == nil {
                status = .permissionRequired(
                    "Allow Accessibility access to pull shortcuts from \(appName)'s menus."
                )
            }
            return
        }

        if dynamicGroup == nil {
            status = .loading
        }

        refreshTask = Task.detached(priority: .userInitiated) { [cache] in
            let extracted = MenuBarShortcutExtractor.extractShortcuts(
                appName: appName,
                bundleIdentifier: bundleIdentifier,
                processIdentifier: processIdentifier
            )

            guard !Task.isCancelled else {
                return
            }

            await MainActor.run {
                guard
                    self.currentCacheKey == cacheKey,
                    self.currentProcessIdentifier == processIdentifier
                else {
                    return
                }

                if let extracted {
                    self.dynamicGroup = extracted
                    self.status = .ready
                    cache.save(group: extracted, for: cacheKey)
                } else if let cached = cache.cachedGroup(for: cacheKey) {
                    self.dynamicGroup = cached
                    self.status = .cached(
                        "Showing cached shortcuts for \(appName)."
                    )
                } else {
                    self.dynamicGroup = nil
                    self.status = .unavailable(
                        "No app-menu shortcuts were found for \(appName)."
                    )
                }
            }
        }
    }

    func requestAccessibilityAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        lastRefreshAt = nil
    }

    private static func cacheKey(appName: String, bundleIdentifier: String?) -> String {
        bundleIdentifier?.normalizedLookupValue ?? appName.normalizedLookupValue
    }
}

enum DiscoveryStatus: Equatable {
    case idle
    case loading
    case ready
    case cached(String)
    case permissionRequired(String)
    case unavailable(String)

    var message: String? {
        switch self {
        case .cached(let message), .permissionRequired(let message), .unavailable(let message):
            return message
        case .loading:
            return "Refreshing live app shortcuts."
        case .idle, .ready:
            return nil
        }
    }

    var requiresPermissionPrompt: Bool {
        if case .permissionRequired = self {
            return true
        }
        return false
    }
}

private enum MenuBarShortcutExtractor {
    static func extractShortcuts(
        appName: String,
        bundleIdentifier: String?,
        processIdentifier: pid_t
    ) -> ShortcutGroup? {
        let applicationElement = AXUIElementCreateApplication(processIdentifier)
        guard
            let menuBar = copyElementAttribute(applicationElement, attribute: kAXMenuBarAttribute),
            let menuBarItems = copyElementArrayAttribute(menuBar, attribute: kAXChildrenAttribute)
        else {
            return nil
        }

        let sections = menuBarItems.compactMap { menuBarItem -> ShortcutSection? in
            guard
                let menuTitle = copyStringAttribute(menuBarItem, attribute: kAXTitleAttribute),
                !menuTitle.isEmpty,
                shouldIncludeMenu(named: menuTitle),
                let menus = copyElementArrayAttribute(menuBarItem, attribute: kAXChildrenAttribute),
                let menu = menus.first
            else {
                return nil
            }

            let shortcuts = collectShortcuts(in: menu)
            guard !shortcuts.isEmpty else {
                return nil
            }

            return ShortcutSection(
                id: "menu-\(menuTitle.normalizedLookupValue)",
                title: menuTitle,
                shortcuts: shortcuts
            )
        }

        guard !sections.isEmpty else {
            return nil
        }

        return ShortcutGroup(
            id: "dynamic-\((bundleIdentifier ?? appName).normalizedLookupValue)",
            title: appName,
            subtitle: "Live shortcuts pulled from \(appName)'s menu bar.",
            appAliases: [appName, bundleIdentifier].compactMap { $0 },
            sections: sections
        )
    }

    static func sanitized(_ group: ShortcutGroup) -> ShortcutGroup? {
        let sections = group.sections.compactMap { section -> ShortcutSection? in
            guard shouldIncludeMenu(named: section.title) else {
                return nil
            }

            let shortcuts = section.shortcuts.filter { shortcut in
                shouldIncludeShortcut(named: shortcut.action)
            }

            guard !shortcuts.isEmpty else {
                return nil
            }

            return ShortcutSection(
                id: section.id,
                title: section.title,
                shortcuts: shortcuts
            )
        }

        guard !sections.isEmpty else {
            return nil
        }

        return ShortcutGroup(
            id: group.id,
            title: group.title,
            subtitle: group.subtitle,
            appAliases: group.appAliases,
            sections: sections
        )
    }

    private static func collectShortcuts(in menuElement: AXUIElement) -> [Shortcut] {
        guard let children = copyElementArrayAttribute(menuElement, attribute: kAXChildrenAttribute) else {
            return []
        }

        return children.flatMap { child in
            collectShortcuts(from: child)
        }
    }

    private static func collectShortcuts(from element: AXUIElement) -> [Shortcut] {
        var nested: [Shortcut] = []

        if let children = copyElementArrayAttribute(element, attribute: kAXChildrenAttribute) {
            nested = children.flatMap { collectShortcuts(from: $0) }
        }

        guard
            let title = copyStringAttribute(element, attribute: kAXTitleAttribute),
            !title.isEmpty,
            shouldIncludeShortcut(named: title),
            let keys = keyboardShortcut(for: element)
        else {
            return nested
        }

        let shortcut = Shortcut(
            id: "\(title.normalizedLookupValue)-\(keys.normalizedLookupValue)",
            keys: keys,
            action: title,
            note: nil
        )

        return [shortcut] + nested
    }

    private static func keyboardShortcut(for element: AXUIElement) -> String? {
        if copyBoolAttribute(element, attribute: kAXEnabledAttribute) == false {
            return nil
        }

        let modifiers = copyIntAttribute(element, attribute: kAXMenuItemCmdModifiersAttribute) ?? 0
        guard let baseKey = commandKeyLabel(for: element) else {
            return nil
        }

        var parts: [String] = []

        if modifiers & 4 != 0 {
            parts.append("Ctrl")
        }
        if modifiers & 2 != 0 {
            parts.append("Option")
        }
        if modifiers & 1 != 0 {
            parts.append("Shift")
        }
        if modifiers & 8 == 0 {
            parts.append("Cmd")
        }

        parts.append(baseKey)
        return parts.joined(separator: " ")
    }

    private static func commandKeyLabel(for element: AXUIElement) -> String? {
        if
            let commandCharacter = copyStringAttribute(element, attribute: kAXMenuItemCmdCharAttribute),
            let normalizedCharacter = normalizedCommandCharacter(commandCharacter)
        {
            return normalizedCharacter
        }

        if let virtualKey = copyIntAttribute(element, attribute: kAXMenuItemCmdVirtualKeyAttribute) {
            return keyLabel(for: virtualKey)
        }

        return nil
    }

    private static func normalizedCommandCharacter(_ character: String) -> String? {
        let trimmed = character.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        if trimmed == " " {
            return "Space"
        }

        if trimmed.count == 1 {
            return trimmed.uppercased()
        }

        return trimmed
    }

    private static func keyLabel(for virtualKey: Int) -> String? {
        let specialKeys: [Int: String] = [
            36: "Return",
            48: "Tab",
            49: "Space",
            51: "Delete",
            53: "Esc",
            115: "Home",
            116: "Page Up",
            117: "Forward Delete",
            119: "End",
            121: "Page Down",
            122: "F1",
            120: "F2",
            99: "F3",
            118: "F4",
            96: "F5",
            97: "F6",
            98: "F7",
            100: "F8",
            101: "F9",
            109: "F10",
            103: "F11",
            111: "F12",
            105: "F13",
            107: "F14",
            113: "F15",
            106: "F16",
            64: "F17",
            79: "F18",
            80: "F19",
            90: "F20",
            123: "Left Arrow",
            124: "Right Arrow",
            125: "Down Arrow",
            126: "Up Arrow"
        ]

        return specialKeys[virtualKey]
    }

    private static func shouldIncludeMenu(named title: String) -> Bool {
        let normalizedTitle = title.normalizedLookupValue
        let excludedMenus: Set<String> = [
            "apple",
            "services"
        ]

        return !excludedMenus.contains(normalizedTitle)
    }

    private static func shouldIncludeShortcut(named title: String) -> Bool {
        let normalizedTitle = normalizedMenuItemTitle(title)

        guard !normalizedTitle.isEmpty else {
            return false
        }

        let excludedTitles: Set<String> = [
            "about",
            "about this mac",
            "check for updates",
            "close",
            "copy",
            "copy style",
            "cut",
            "delete",
            "deselect all",
            "enter full screen",
            "export",
            "find",
            "find next",
            "find previous",
            "go to line",
            "hide",
            "hide others",
            "logout",
            "minimize",
            "new tab",
            "new window",
            "open",
            "open recent",
            "page setup",
            "paste",
            "paste and match style",
            "preferences",
            "print",
            "quit",
            "redo",
            "replace",
            "save",
            "save as",
            "save all",
            "select all",
            "services",
            "settings",
            "show all",
            "show toolbar",
            "show tab bar",
            "spelling and grammar",
            "start dictation",
            "symbols and emoji",
            "toggle fullscreen",
            "undo",
            "use selection for find",
            "zoom"
        ]

        let excludedPrefixes = [
            "about ",
            "hide ",
            "quit ",
            "services",
            "show ",
            "switch to ",
            "tab "
        ]

        if excludedTitles.contains(normalizedTitle) {
            return false
        }

        if excludedPrefixes.contains(where: { normalizedTitle.hasPrefix($0) }) {
            return false
        }

        return true
    }

    private static func normalizedMenuItemTitle(_ title: String) -> String {
        let trimmed = title
            .replacingOccurrences(of: "…", with: "")
            .replacingOccurrences(of: "...", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        return trimmed
    }

    private static func copyElementAttribute(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else {
            return nil
        }

        return (value as! AXUIElement)
    }

    private static func copyElementArrayAttribute(_ element: AXUIElement, attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else {
            return nil
        }

        return value as? [AXUIElement]
    }

    private static func copyStringAttribute(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else {
            return nil
        }

        return value as? String
    }

    private static func copyIntAttribute(_ element: AXUIElement, attribute: String) -> Int? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else {
            return nil
        }

        return value as? Int
    }

    private static func copyBoolAttribute(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else {
            return nil
        }

        return value as? Bool
    }
}

private final class ShortcutCacheStore {
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private let cacheURL: URL

    private var entries: [String: CachedShortcutEntry] = [:]

    init(fileManager: FileManager = .default) {
        let baseDirectory = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")

        cacheURL = baseDirectory
            .appendingPathComponent("CheatSheet", isDirectory: true)
            .appendingPathComponent("shortcut-cache.json")

        load()
    }

    func cachedGroup(for key: String) -> ShortcutGroup? {
        guard let entry = entries[key] else {
            return nil
        }

        let sanitized = MenuBarShortcutExtractor.sanitized(entry.group)

        switch sanitized {
        case .some(let sanitizedGroup):
            if sanitizedGroup != entry.group {
                entries[key] = CachedShortcutEntry(group: sanitizedGroup, updatedAt: entry.updatedAt)
                persist()
            }
            return sanitizedGroup
        case .none:
            entries.removeValue(forKey: key)
            persist()
            return nil
        }
    }

    func save(group: ShortcutGroup, for key: String) {
        guard let sanitizedGroup = MenuBarShortcutExtractor.sanitized(group) else {
            entries.removeValue(forKey: key)
            persist()
            return
        }

        entries[key] = CachedShortcutEntry(group: sanitizedGroup, updatedAt: Date())
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: cacheURL) else {
            return
        }

        do {
            entries = try decoder.decode([String: CachedShortcutEntry].self, from: data)
        } catch {
            NSLog("Could not decode cached shortcuts: \(error)")
        }
    }

    private func persist() {
        do {
            let directory = cacheURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try encoder.encode(entries)
            try data.write(to: cacheURL, options: .atomic)
        } catch {
            NSLog("Could not save cached shortcuts: \(error)")
        }
    }
}

private struct CachedShortcutEntry: Codable {
    let group: ShortcutGroup
    let updatedAt: Date
}
