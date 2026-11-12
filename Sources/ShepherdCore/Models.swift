import Foundation

public enum ShepherdInfo {
    public static let version = "0.1.0"
    public static let bundleIdentifier = "dev.shepherd.Shepherd"
}

/// A named collection of file types that should all open with the same application.
public struct FileGroup: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var items: [TypeRef]
    /// Bundle identifier of the assigned application, nil when not configured.
    public var app: String?

    public init(id: UUID = UUID(), name: String, symbol: String = "folder", items: [TypeRef], app: String? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.items = items
        self.app = app
    }
}

/// A per-type assignment that beats any group assignment.
public struct Override: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var type: TypeRef
    public var app: String

    public init(id: UUID = UUID(), type: TypeRef, app: String) {
        self.id = id
        self.type = type
        self.app = app
    }
}

/// An assignment for a URL scheme such as `http` or `mailto`.
public struct SchemeAssignment: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var scheme: String
    public var app: String?

    public init(id: UUID = UUID(), scheme: String, app: String? = nil) {
        self.id = id
        self.scheme = scheme
        self.app = app
    }
}

public struct Profile: Codable, Hashable, Sendable {
    public var version: Int
    public var groups: [FileGroup]
    public var overrides: [Override]
    public var schemes: [SchemeAssignment]

    public init(version: Int = 1, groups: [FileGroup] = [], overrides: [Override] = [], schemes: [SchemeAssignment] = []) {
        self.version = version
        self.groups = groups
        self.overrides = overrides
        self.schemes = schemes
    }

    public static var `default`: Profile {
        Profile(groups: DefaultGroups.make(), schemes: ["http", "https", "mailto"].map { SchemeAssignment(scheme: $0) })
    }

    /// Sets (or removes, when `app` is nil) the override for a type.
    public mutating func setOverride(_ type: TypeRef, app: String?) {
        if let app {
            if let index = overrides.firstIndex(where: { $0.type == type }) {
                overrides[index].app = app
            } else {
                overrides.append(Override(type: type, app: app))
            }
        } else {
            overrides.removeAll { $0.type == type }
        }
    }

    public func override(for type: TypeRef) -> Override? {
        overrides.first { $0.type == type }
    }

    /// Sets the app for a scheme, adding the scheme if it is not configured yet.
    public mutating func setScheme(_ scheme: String, app: String?) {
        if let index = schemes.firstIndex(where: { $0.scheme == scheme }) {
            schemes[index].app = app
        } else {
            schemes.append(SchemeAssignment(scheme: scheme, app: app))
        }
    }
}

public struct AppSettings: Codable, Hashable, Sendable {
    /// Re-apply the configuration at every login (via a LaunchAgent).
    public var enforceAtLogin = false
    public var showMenuBarIcon = true
    /// Watch LaunchServices for changes while the app runs.
    public var watchForChanges = true
    /// Restore drifted defaults automatically instead of only flagging them.
    public var autoRestore = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        enforceAtLogin = try c.decodeIfPresent(Bool.self, forKey: .enforceAtLogin) ?? d.enforceAtLogin
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? d.showMenuBarIcon
        watchForChanges = try c.decodeIfPresent(Bool.self, forKey: .watchForChanges) ?? d.watchForChanges
        autoRestore = try c.decodeIfPresent(Bool.self, forKey: .autoRestore) ?? d.autoRestore
    }
}

public enum ShepherdError: LocalizedError, Equatable {
    case unknownType(String)
    case appNotInstalled(String)
    case invalidScheme(String)
    case parse(line: Int, message: String)
    case unsupportedFile(String)
    case rejected(app: String, target: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .unknownType(let t): "Unknown file type '\(t)'"
        case .appNotInstalled(let id): "Application '\(id)' is not installed"
        case .invalidScheme(let s): "Invalid URL scheme '\(s)'"
        case .parse(let line, let message): "Line \(line): \(message)"
        case .unsupportedFile(let name): "Unsupported file '\(name)' (use .json or .duti)"
        case .rejected(let app, let target, let reason):
            "macOS did not set \(app) for \(target): the change was declined in the confirmation dialog, or the app does not support this type (\(reason))"
        }
    }
}
