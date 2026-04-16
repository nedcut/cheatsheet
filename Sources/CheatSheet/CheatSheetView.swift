import SwiftUI

struct CheatSheetView: View {
    let library: ShortcutLibrary
    @ObservedObject var frontmostAppMonitor: FrontmostAppMonitor
    @ObservedObject var liveShortcutProvider: LiveShortcutProvider

    @State private var selectedGroupID = PickerOption.suggestedID
    @State private var query = ""

    private let refreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var selectedGroup: ShortcutGroup? {
        switch selectedGroupID {
        case PickerOption.suggestedID:
            return suggestedGroup ?? fallbackGroup
        case PickerOption.dynamicID:
            return liveShortcutProvider.dynamicGroup ?? fallbackGroup
        default:
            return library.groups.first(where: { $0.id == selectedGroupID }) ?? fallbackGroup
        }
    }

    private var fallbackGroup: ShortcutGroup? {
        library.defaultGroup(
            for: frontmostAppMonitor.appName,
            bundleIdentifier: frontmostAppMonitor.bundleIdentifier
        )
    }

    private var suggestedGroup: ShortcutGroup? {
        let dynamicGroup = liveShortcutProvider.dynamicGroup
        let relatedGroups = library.suggestedGroups(
            appName: frontmostAppMonitor.appName,
            bundleIdentifier: frontmostAppMonitor.bundleIdentifier
        )

        guard dynamicGroup != nil || !relatedGroups.isEmpty else {
            return nil
        }

        var sections: [ShortcutSection] = []

        if let dynamicGroup {
            sections.append(
                contentsSection(
                    title: "\(dynamicGroup.title) menus",
                    shortcuts: dynamicGroup.sections.flatMap(\.shortcuts)
                )
            )
        }

        for group in relatedGroups {
            for section in group.sections {
                sections.append(
                    ShortcutSection(
                        id: "suggested-\(group.id)-\(section.id)",
                        title: "\(group.title) - \(section.title)",
                        shortcuts: section.shortcuts
                    )
                )
            }
        }

        let subtitle: String
        if dynamicGroup != nil && !relatedGroups.isEmpty {
            subtitle = "Live shortcuts from \(frontmostAppMonitor.appName), plus related cheat sheets."
        } else if dynamicGroup != nil {
            subtitle = "Live shortcuts pulled from \(frontmostAppMonitor.appName)'s menu bar."
        } else {
            subtitle = "Related cheat sheets for \(frontmostAppMonitor.appName)."
        }

        return ShortcutGroup(
            id: PickerOption.suggestedID,
            title: "Suggested",
            subtitle: subtitle,
            appAliases: [],
            sections: sections
        )
    }

    private var displayBlocks: [DisplayBlock] {
        if selectedGroupID == PickerOption.suggestedID {
            return filteredSuggestedBlocks
        }

        guard let selectedGroup else {
            return []
        }

        let filteredSections = filteredSections(in: selectedGroup.sections)
        guard !filteredSections.isEmpty else {
            return []
        }

        return [
            DisplayBlock(
                id: selectedGroup.id,
                title: selectedGroup.title,
                subtitle: selectedGroup.subtitle,
                sourceKind: .curated(group: selectedGroup),
                sections: filteredSections,
                status: nil
            )
        ]
    }

    private var pickerOptions: [PickerOption] {
        var options: [PickerOption] = []

        if suggestedGroup != nil || fallbackGroup != nil {
            options.append(PickerOption(id: PickerOption.suggestedID, title: "Suggested"))
        }

        if liveShortcutProvider.dynamicGroup != nil {
            options.append(PickerOption(id: PickerOption.dynamicID, title: frontmostAppMonitor.appName))
        }

        options.append(contentsOf: library.groups.map { PickerOption(id: $0.id, title: $0.title) })
        return options
    }

    private var suggestedBlocks: [DisplayBlock] {
        var blocks: [DisplayBlock] = []

        if let dynamicGroup = liveShortcutProvider.dynamicGroup {
            blocks.append(
                DisplayBlock(
                    id: "live-\(dynamicGroup.id)",
                    title: frontmostAppMonitor.appName,
                    subtitle: "Live shortcuts from the app menus.",
                    sourceKind: .frontmostApp(
                        name: frontmostAppMonitor.appName,
                        bundleURL: frontmostAppMonitor.bundleURL
                    ),
                    sections: dynamicGroup.sections,
                    status: liveShortcutProvider.status
                )
            )
        } else if frontmostAppMonitor.processIdentifier != nil {
            blocks.append(
                DisplayBlock(
                    id: "live-placeholder-\(frontmostAppMonitor.appName.normalizedLookupValue)",
                    title: frontmostAppMonitor.appName,
                    subtitle: "Live shortcuts from the app menus.",
                    sourceKind: .frontmostApp(
                        name: frontmostAppMonitor.appName,
                        bundleURL: frontmostAppMonitor.bundleURL
                    ),
                    sections: [],
                    status: liveShortcutProvider.status
                )
            )
        }

        for group in library.suggestedGroups(
            appName: frontmostAppMonitor.appName,
            bundleIdentifier: frontmostAppMonitor.bundleIdentifier
        ) {
            blocks.append(
                DisplayBlock(
                    id: "related-\(group.id)",
                    title: group.title,
                    subtitle: group.subtitle,
                    sourceKind: .curated(group: group),
                    sections: group.sections,
                    status: nil
                )
            )
        }

        return blocks
    }

    private var filteredSuggestedBlocks: [DisplayBlock] {
        suggestedBlocks.compactMap { block in
            let sections = filteredSections(in: block.sections)
            let shouldKeepEmptyBlock = sections.isEmpty && queryIsEmpty && block.sourceKind.isFrontmostApp

            guard !sections.isEmpty || shouldKeepEmptyBlock else {
                return nil
            }

            return DisplayBlock(
                id: block.id,
                title: block.title,
                subtitle: block.subtitle,
                sourceKind: block.sourceKind,
                sections: sections,
                status: block.status
            )
        }
    }

    private var queryIsEmpty: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func filteredSections(in sections: [ShortcutSection]) -> [ShortcutSection] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            return sections
        }

        return sections.compactMap { section in
            let shortcuts = section.shortcuts.filter { shortcut in
                shortcut.keys.localizedCaseInsensitiveContains(trimmedQuery)
                    || shortcut.action.localizedCaseInsensitiveContains(trimmedQuery)
                    || (shortcut.note?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
                    || section.title.localizedCaseInsensitiveContains(trimmedQuery)
            }

            guard !shortcuts.isEmpty else {
                return nil
            }

            return ShortcutSection(id: section.id, title: section.title, shortcuts: shortcuts)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            if library.groups.isEmpty {
                EmptyLibraryView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
            }
        }
        .frame(width: 420, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            refreshSuggestions()
        }
        .onReceive(refreshTimer) { _ in
            frontmostAppMonitor.refresh()
        }
        .onChange(of: frontmostAppMonitor.bundleIdentifier) { _ in
            refreshSuggestions()
        }
        .onChange(of: frontmostAppMonitor.processIdentifier) { _ in
            refreshSuggestions()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Shortcuts")
                        .font(.system(size: 24, weight: .semibold))

                    Text("Frontmost: \(frontmostAppMonitor.appName)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }

            Picker("Shortcut set", selection: $selectedGroupID) {
                ForEach(pickerOptions) { option in
                    Text(option.title).tag(option.id)
                }
            }
            .pickerStyle(.menu)

            SearchField(text: $query)
        }
        .padding(18)
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(displayBlocks) { block in
                    SourceBlockView(block: block) {
                        liveShortcutProvider.requestAccessibilityAccess()
                    }
                }

                if displayBlocks.isEmpty {
                    NoResultsView(query: query)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                }
            }
            .padding(18)
        }
    }

    private func refreshSuggestions() {
        frontmostAppMonitor.refresh()

        if selectedGroupID == PickerOption.suggestedID || selectedGroupID.isEmpty {
            selectedGroupID = PickerOption.suggestedID
        }

        liveShortcutProvider.refresh(
            appName: frontmostAppMonitor.appName,
            bundleIdentifier: frontmostAppMonitor.bundleIdentifier,
            processIdentifier: frontmostAppMonitor.processIdentifier
        )
    }
}

private struct PickerOption: Identifiable {
    static let suggestedID = "__suggested__"
    static let dynamicID = "__dynamic__"

    let id: String
    let title: String
}

private struct GroupSummary: View {
    let group: ShortcutGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(group.title)
                .font(.title3.weight(.semibold))

            Text(group.subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ShortcutSectionView: View {
    let section: ShortcutSection

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(section.title)
                .font(.headline)

            VStack(spacing: 8) {
                ForEach(section.shortcuts) { shortcut in
                    ShortcutRow(shortcut: shortcut)
                }
            }
        }
    }
}

private struct SourceBlockView: View {
    let block: DisplayBlock
    let requestAccessibilityAccess: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                SourceIconView(sourceKind: block.sourceKind)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(block.title)
                            .font(.title3.weight(.semibold))

                        if let badge = block.badge {
                            SourceBadge(text: badge.text, tone: badge.tone)
                        }
                    }

                    Text(block.subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            if let message = block.status?.message {
                DiscoveryMessage(
                    message: message,
                    showsAction: block.status?.requiresPermissionPrompt == true
                ) {
                    requestAccessibilityAccess()
                }
            }

            if block.sections.isEmpty && block.status == .loading {
                ProgressView()
                    .controlSize(.small)
            }

            ForEach(block.sections) { section in
                ShortcutSectionView(section: section)
            }
        }
    }
}

private struct DiscoveryMessage: View {
    let message: String
    let showsAction: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles.rectangle.stack")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if showsAction {
                    Button("Enable live app shortcuts", action: action)
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

private struct SourceIconView: View {
    let sourceKind: SourceKind

    var body: some View {
        Group {
            switch sourceKind {
            case .frontmostApp(_, let bundleURL):
                if let bundleURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: bundleURL.path))
                        .resizable()
                        .interpolation(.high)
                } else {
                    Image(systemName: "app")
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                }
            case .curated(let group):
                Image(systemName: curatedSymbol(for: group))
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            }
        }
        .frame(width: 32, height: 32)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    private func curatedSymbol(for group: ShortcutGroup) -> String {
        switch group.id {
        case "tmux":
            return "rectangle.split.3x1"
        case "terminal", "iterm2":
            return "terminal"
        case "finder":
            return "folder"
        case "vscode":
            return "chevron.left.forwardslash.chevron.right"
        default:
            return "sparkles"
        }
    }
}

private struct SourceBadge: View {
    enum Tone {
        case active
        case quiet
        case warning
    }

    let text: String
    let tone: Tone

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(backgroundColor)
            )
    }

    private var foregroundColor: Color {
        switch tone {
        case .active:
            return Color(nsColor: .systemGreen)
        case .quiet:
            return .secondary
        case .warning:
            return Color(nsColor: .systemOrange)
        }
    }

    private var backgroundColor: Color {
        switch tone {
        case .active:
            return Color(nsColor: .systemGreen).opacity(0.14)
        case .quiet:
            return Color(nsColor: .quaternaryLabelColor).opacity(0.2)
        case .warning:
            return Color(nsColor: .systemOrange).opacity(0.14)
        }
    }
}

private struct ShortcutRow: View {
    let shortcut: Shortcut

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(shortcut.keys)
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                )
                .accessibilityLabel("Keys \(shortcut.keys)")

            VStack(alignment: .leading, spacing: 3) {
                Text(shortcut.action)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)

                if let note = shortcut.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)
        }
    }
}

private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField("Search keys or actions", text: $text)
                .textFieldStyle(.plain)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

private struct EmptyLibraryView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("No shortcuts found")
                .font(.headline)
            Text("Add shortcut groups to the bundled JSON file or ~/.cheatsheet/shortcuts.json.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

private struct NoResultsView: View {
    let query: String

    var body: some View {
        VStack(spacing: 8) {
            Text("No matches")
                .font(.headline)
            Text("Nothing matched \"\(query)\".")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    CheatSheetView(
        library: ShortcutLibrary(groups: PreviewData.groups),
        frontmostAppMonitor: FrontmostAppMonitor(),
        liveShortcutProvider: LiveShortcutProvider()
    )
}

private enum PreviewData {
    static let groups = [
        ShortcutGroup(
            id: "tmux",
            title: "tmux",
            subtitle: "Terminal multiplexer basics.",
            appAliases: ["Terminal"],
            sections: [
                ShortcutSection(
                    id: "sessions",
                    title: "Sessions",
                    shortcuts: [
                        Shortcut(id: "new-window", keys: "prefix c", action: "Create a new window", note: "Default prefix is Ctrl-b.")
                    ]
                )
            ]
        )
    ]
}

private struct DisplayBlock: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let sourceKind: SourceKind
    let sections: [ShortcutSection]
    let status: DiscoveryStatus?

    var badge: (text: String, tone: SourceBadge.Tone)? {
        switch status {
        case .ready:
            return ("Live", .active)
        case .cached:
            return ("Cached", .quiet)
        case .permissionRequired:
            return ("Needs Access", .warning)
        case .loading:
            return ("Refreshing", .quiet)
        case .unavailable:
            return ("No Menu Shortcuts", .quiet)
        case .idle, .none:
            switch sourceKind {
            case .frontmostApp:
                return nil
            case .curated:
                return ("Related", .quiet)
            }
        }
    }
}

private enum SourceKind {
    case frontmostApp(name: String, bundleURL: URL?)
    case curated(group: ShortcutGroup)

    var isFrontmostApp: Bool {
        if case .frontmostApp = self {
            return true
        }
        return false
    }
}

private func contentsSection(title: String, shortcuts: [Shortcut]) -> ShortcutSection {
    ShortcutSection(
        id: title.normalizedLookupValue,
        title: title,
        shortcuts: shortcuts
    )
}
