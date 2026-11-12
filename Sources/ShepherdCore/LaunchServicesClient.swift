import AppKit
import Foundation

/// Read/write access to the system's default-application database. Mockable for tests.
public protocol LaunchServicesClient: Sendable {
    func defaultApp(for type: TypeRef) -> String?
    func candidateApps(for type: TypeRef) -> [String]
    func defaultApp(forScheme scheme: String) -> String?
    func candidateApps(forScheme scheme: String) -> [String]
    func appURL(for bundleID: String) -> URL?
    func setDefault(app bundleID: String, for type: TypeRef) async throws
    func setDefault(app bundleID: String, forScheme scheme: String) async throws
}

extension LaunchServicesClient {
    public func isInstalled(_ bundleID: String) -> Bool { appURL(for: bundleID) != nil }
}

/// The real implementation on top of `NSWorkspace` (macOS 12+ APIs).
public final class NSWorkspaceClient: LaunchServicesClient, @unchecked Sendable {
    private let workspace = NSWorkspace.shared

    public init() {}

    public func defaultApp(for type: TypeRef) -> String? {
        guard let ut = type.utType, let url = workspace.urlForApplication(toOpen: ut) else { return nil }
        return Self.bundleID(of: url)
    }

    public func candidateApps(for type: TypeRef) -> [String] {
        guard let ut = type.utType else { return [] }
        return Self.uniqueBundleIDs(workspace.urlsForApplications(toOpen: ut))
    }

    public func defaultApp(forScheme scheme: String) -> String? {
        guard let probe = Self.probeURL(scheme), let url = workspace.urlForApplication(toOpen: probe) else { return nil }
        return Self.bundleID(of: url)
    }

    public func candidateApps(forScheme scheme: String) -> [String] {
        guard let probe = Self.probeURL(scheme) else { return [] }
        return Self.uniqueBundleIDs(workspace.urlsForApplications(toOpen: probe))
    }

    public func appURL(for bundleID: String) -> URL? {
        workspace.urlForApplication(withBundleIdentifier: bundleID)
    }

    public func setDefault(app bundleID: String, for type: TypeRef) async throws {
        guard let ut = type.utType else { throw ShepherdError.unknownType(type.raw) }
        guard let url = appURL(for: bundleID) else { throw ShepherdError.appNotInstalled(bundleID) }
        do {
            try await workspace.setDefaultApplication(at: url, toOpen: ut)
        } catch {
            throw ShepherdError.rejected(app: bundleID, target: type.raw, reason: error.localizedDescription)
        }
    }

    public func setDefault(app bundleID: String, forScheme scheme: String) async throws {
        guard URLSchemes.normalize(scheme) != nil else { throw ShepherdError.invalidScheme(scheme) }
        guard let url = appURL(for: bundleID) else { throw ShepherdError.appNotInstalled(bundleID) }
        do {
            try await workspace.setDefaultApplication(at: url, toOpenURLsWithScheme: scheme)
        } catch {
            throw ShepherdError.rejected(app: bundleID, target: "\(scheme):", reason: error.localizedDescription)
        }
    }

    // MARK: Helpers

    static func probeURL(_ scheme: String) -> URL? {
        URL(string: "\(scheme)://example.com") ?? URL(string: "\(scheme):")
    }

    static func bundleID(of url: URL) -> String? {
        Bundle(url: url)?.bundleIdentifier
    }

    /// De-duplicates apps that are installed more than once, keeping the system's order.
    static func uniqueBundleIDs(_ urls: [URL]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for url in urls {
            guard let id = bundleID(of: url), seen.insert(id.lowercased()).inserted else { continue }
            result.append(id)
        }
        return result
    }
}
