#if DEBUG
import AppKit
import ShepherdCore

/// Debug-only: `SHEPHERD_FAKE_LS=1` reads the real LaunchServices database but keeps all writes in memory,
/// so the apply flow can be exercised without changing the user's defaults.
final class InMemoryWriteClient: LaunchServicesClient, @unchecked Sendable {
    private let base = NSWorkspaceClient()
    private var written: [String: String] = [:]
    private let lock = NSLock()

    private func get(_ key: String) -> String? { lock.lock(); defer { lock.unlock() }; return written[key] }
    private func set(_ key: String, _ value: String) { lock.lock(); written[key] = value; lock.unlock() }

    func defaultApp(for type: TypeRef) -> String? { get(type.raw) ?? base.defaultApp(for: type) }
    func candidateApps(for type: TypeRef) -> [String] { base.candidateApps(for: type) }
    func defaultApp(forScheme scheme: String) -> String? { get("scheme:" + scheme) ?? base.defaultApp(forScheme: scheme) }
    func candidateApps(forScheme scheme: String) -> [String] { base.candidateApps(forScheme: scheme) }
    func appURL(for bundleID: String) -> URL? { base.appURL(for: bundleID) }
    func setDefault(app bundleID: String, for type: TypeRef) async throws {
        try await Task.sleep(for: .milliseconds(150))
        set(type.raw, bundleID)
    }
    func setDefault(app bundleID: String, forScheme scheme: String) async throws {
        try await Task.sleep(for: .milliseconds(150))
        set("scheme:" + scheme, bundleID)
    }
}

/// Debug-only: `SHEPHERD_SNAPSHOT=<dir>` makes the app walk through its sidebar sections and write a PNG
/// of its own window for each (no screen-recording permission needed), then quit.
enum DebugSnapshots {
    static let selectNotification = Notification.Name("ShepherdDebugSelect")

    @MainActor
    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["SHEPHERD_SNAPSHOT"] else { return }
        let steps = ProcessInfo.processInfo.environment["SHEPHERD_SNAPSHOT_STEPS"]?.split(separator: ",").map(String.init)
            ?? ["status", "group0", "group3", "overrides", "schemes", "apply"]
        for (index, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(index) * 1.5) {
                NotificationCenter.default.post(name: selectNotification, object: step)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.9 + Double(index) * 1.5) {
                snapshot(to: URL(fileURLWithPath: dir).appendingPathComponent("\(index)-\(step).png"))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5 + Double(steps.count) * 1.5) { NSApp.terminate(nil) }
    }

    @MainActor
    private static func snapshot(to url: URL) {
        let windows = NSApp.windows.filter { $0.isVisible && $0.frame.width > 300 }
        // Prefer an attached sheet if one is open.
        guard let window = windows.compactMap(\.attachedSheet).first ?? windows.first,
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
