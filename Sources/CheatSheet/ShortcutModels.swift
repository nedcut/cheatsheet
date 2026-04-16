import Foundation

struct ShortcutGroup: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let appAliases: [String]
    let sections: [ShortcutSection]
}

struct ShortcutSection: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let shortcuts: [Shortcut]
}

struct Shortcut: Codable, Identifiable, Hashable {
    let id: String
    let keys: String
    let action: String
    let note: String?
}

struct ShortcutLibrary {
    let groups: [ShortcutGroup]

    static func load() -> ShortcutLibrary {
        let builtInGroups = loadBuiltInGroups()
        let userGroups = loadUserGroups()
        return ShortcutLibrary(groups: builtInGroups + userGroups)
    }

    func defaultGroup(for appName: String, bundleIdentifier: String?) -> ShortcutGroup? {
        if let exactMatch = groupMatching(appName: appName, bundleIdentifier: bundleIdentifier) {
            return exactMatch
        }

        if isTerminalLike(appName: appName, bundleIdentifier: bundleIdentifier) {
            return groups.first { $0.id == "tmux" }
        }

        return groups.first { $0.id == "tmux" } ?? groups.first
    }

    func groupMatching(appName: String, bundleIdentifier: String?) -> ShortcutGroup? {
        let normalizedAppName = appName.normalizedLookupValue
        let normalizedBundleIdentifier = bundleIdentifier?.normalizedLookupValue

        return groups.first { group in
            group.appAliases.contains { alias in
                let normalizedAlias = alias.normalizedLookupValue
                return normalizedAlias == normalizedAppName || normalizedAlias == normalizedBundleIdentifier
            }
        }
    }

    func suggestedGroups(appName: String, bundleIdentifier: String?) -> [ShortcutGroup] {
        var result: [ShortcutGroup] = []

        if let directMatch = groupMatching(appName: appName, bundleIdentifier: bundleIdentifier) {
            result.append(directMatch)
        }

        if isTerminalLike(appName: appName, bundleIdentifier: bundleIdentifier),
           let tmuxGroup = groups.first(where: { $0.id == "tmux" }),
           !result.contains(tmuxGroup) {
            result.insert(tmuxGroup, at: 0)
        }

        return result
    }

    func isTerminalLike(appName: String, bundleIdentifier: String?) -> Bool {
        let candidates = [appName, bundleIdentifier].compactMap { $0?.normalizedLookupValue }
        let terminalAliases = [
            "terminal",
            "com.apple.terminal",
            "iterm2",
            "com.googlecode.iterm2",
            "wezterm",
            "com.github.wez.wezterm",
            "ghostty",
            "com.mitchellh.ghostty",
            "warp",
            "dev.warp.warp-stable"
        ]

        return candidates.contains { candidate in
            terminalAliases.contains(candidate)
        }
    }

    private static func loadBuiltInGroups() -> [ShortcutGroup] {
        let candidateURLs = [
            Bundle.main.resourceURL?
                .appendingPathComponent("CheatSheet_CheatSheet.bundle")
                .appendingPathComponent("shortcuts.json"),
            Bundle.main.bundleURL
                .appendingPathComponent("CheatSheet_CheatSheet.bundle")
                .appendingPathComponent("shortcuts.json"),
            Bundle.module.url(forResource: "shortcuts", withExtension: "json")
        ]

        guard let url = candidateURLs.compactMap({ $0 }).first(where: {
            FileManager.default.fileExists(atPath: $0.path)
        }) else {
            return []
        }

        return loadGroups(from: url)
    }

    private static func loadUserGroups() -> [ShortcutGroup] {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cheatsheet")
            .appendingPathComponent("shortcuts.json")

        return loadGroups(from: url)
    }

    private static func loadGroups(from url: URL) -> [ShortcutGroup] {
        guard let data = try? Data(contentsOf: url) else {
            return []
        }

        do {
            return try JSONDecoder().decode([ShortcutGroup].self, from: data)
        } catch {
            NSLog("Could not load shortcut groups from \(url.path): \(error)")
            return []
        }
    }
}

extension String {
    var normalizedLookupValue: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}
