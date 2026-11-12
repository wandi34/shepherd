import Foundation

/// Installs a per-user LaunchAgent that runs `Shepherd apply --headless` at every login.
///
/// A plain LaunchAgent is used instead of `SMAppService` because it also works for
/// unsigned/ad-hoc-signed local builds. macOS lists it under
/// System Settings → General → Login Items → "Allow in the Background".
public struct LoginAgent: Sendable {
    public static let label = "dev.shepherd.apply"

    public let directory: URL

    public init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents", isDirectory: true)) {
        self.directory = directory
    }

    public var plistURL: URL { directory.appendingPathComponent("\(Self.label).plist") }

    public static var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Shepherd/login-apply.log")
    }

    public var isInstalled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    /// The executable the installed agent points to, if any.
    public var installedExecutable: String? {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String] else { return nil }
        return args.first
    }

    public func plist(executablePath: String) -> [String: Any] {
        [
            "Label": Self.label,
            "ProgramArguments": [executablePath, "apply", "--headless"],
            "RunAtLoad": true,
            "ProcessType": "Background",
            "StandardOutPath": Self.logURL.path,
            "StandardErrorPath": Self.logURL.path,
        ]
    }

    /// Writes the agent. It is picked up by launchd at the next login.
    public func install(executablePath: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: Self.logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist(executablePath: executablePath), format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)
    }

    public func uninstall() throws {
        let launchctl = Process()
        launchctl.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        launchctl.arguments = ["bootout", "gui/\(getuid())/\(Self.label)"]
        launchctl.standardOutput = FileHandle.nullDevice
        launchctl.standardError = FileHandle.nullDevice
        try? launchctl.run()
        launchctl.waitUntilExit()  // fails harmlessly when the agent is not loaded
        if isInstalled { try FileManager.default.removeItem(at: plistURL) }
    }
}
