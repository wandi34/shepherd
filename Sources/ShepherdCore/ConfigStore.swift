import Foundation

/// Persists the profile and settings as JSON in `~/Library/Application Support/Shepherd/`.
/// The GUI and the command-line/login mode share these files.
public struct ConfigStore: Sendable {
    public let directory: URL

    /// `~/Library/Application Support/Shepherd`, or `$SHEPHERD_CONFIG_DIR` when set (useful for testing).
    public static var defaultDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["SHEPHERD_CONFIG_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shepherd", isDirectory: true)
    }

    public init(directory: URL = ConfigStore.defaultDirectory) {
        self.directory = directory
    }

    public var profileURL: URL { directory.appendingPathComponent("profile.json") }
    public var settingsURL: URL { directory.appendingPathComponent("settings.json") }

    /// Loads the profile, or returns the default profile when none has been saved yet.
    public func loadProfile() throws -> Profile {
        guard FileManager.default.fileExists(atPath: profileURL.path) else { return .default }
        return try Self.decodeProfile(Data(contentsOf: profileURL))
    }

    public func save(_ profile: Profile) throws {
        try write(Self.encode(profile), to: profileURL)
    }

    public func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return settings
    }

    public func save(_ settings: AppSettings) throws {
        try write(Self.encode(settings), to: settingsURL)
    }

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    public static func decodeProfile(_ data: Data) throws -> Profile {
        try JSONDecoder().decode(Profile.self, from: data)
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

/// Importing and exporting profile files in either format.
public enum ProfileFiles {
    public static func importFile(at url: URL, into profile: Profile) throws -> Profile {
        switch url.pathExtension.lowercased() {
        case "json":
            return try ConfigStore.decodeProfile(Data(contentsOf: url))
        case "duti", "txt", "":
            var result = profile
            let text = try String(contentsOf: url, encoding: .utf8)
            DutiFormat.merge(try DutiFormat.parse(text), into: &result)
            return result
        default:
            throw ShepherdError.unsupportedFile(url.lastPathComponent)
        }
    }

    public static func exportData(_ profile: Profile, asJSON: Bool) throws -> Data {
        asJSON ? try ConfigStore.encode(profile) : Data(DutiFormat.export(profile).utf8)
    }
}
