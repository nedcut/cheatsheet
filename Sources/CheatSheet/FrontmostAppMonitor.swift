import AppKit

final class FrontmostAppMonitor: ObservableObject {
    @Published private(set) var appName: String = "Current App"
    @Published private(set) var bundleIdentifier: String?
    @Published private(set) var bundleURL: URL?
    @Published private(set) var processIdentifier: pid_t?

    private var observer: NSObjectProtocol?
    private var pollTimer: Timer?
    private let currentProcessIdentifier = ProcessInfo.processInfo.processIdentifier

    init(workspace: NSWorkspace = .shared) {
        refresh(workspace: workspace)
        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else {
                return
            }

            self?.update(with: app)
        }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.refresh(workspace: workspace)
        }
        RunLoop.main.add(pollTimer!, forMode: .common)
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        pollTimer?.invalidate()
    }

    func refresh(workspace: NSWorkspace = .shared) {
        guard let app = workspace.frontmostApplication else {
            return
        }

        update(with: app)
    }

    private func update(with app: NSRunningApplication) {
        guard app.processIdentifier != currentProcessIdentifier else {
            return
        }

        let nextAppName = app.localizedName ?? "Current App"
        let nextBundleIdentifier = app.bundleIdentifier
        let nextBundleURL = app.bundleURL
        let nextProcessIdentifier = app.processIdentifier

        guard
            nextAppName != appName
                || nextBundleIdentifier != bundleIdentifier
                || nextBundleURL != bundleURL
                || nextProcessIdentifier != processIdentifier
        else {
            return
        }

        appName = nextAppName
        bundleIdentifier = nextBundleIdentifier
        bundleURL = nextBundleURL
        processIdentifier = nextProcessIdentifier
    }
}
