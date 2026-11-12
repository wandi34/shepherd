import Foundation

/// One row of the status view: what is configured vs. what the system currently uses.
public struct StatusEntry: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case type(TypeRef)
        case scheme(String)
    }

    public enum State: String, Hashable, Sendable, CaseIterable {
        case matches, differs, unconfigured, appMissing, unknownType

        public var label: String {
            switch self {
            case .matches: "Matches"
            case .differs: "Differs"
            case .unconfigured: "Not configured"
            case .appMissing: "App missing"
            case .unknownType: "Unknown type"
            }
        }
    }

    public let kind: Kind
    public let current: String?
    public let desired: String?
    public let source: String?
    public let state: State

    public var id: String {
        switch kind {
        case .type(let t): "type:\(t.raw)"
        case .scheme(let s): "scheme:\(s)"
        }
    }

    public var label: String {
        switch kind {
        case .type(let t): t.raw
        case .scheme(let s): "\(s):"
        }
    }

    /// The UTI for type entries, the scheme for scheme entries.
    public var detail: String {
        switch kind {
        case .type(let t): t.resolvedIdentifier ?? "—"
        case .scheme: "URL scheme"
        }
    }

    /// macOS asks the user before changing these, so they are never applied silently.
    public var requiresConfirmation: Bool {
        if case .scheme(let s) = kind { return URLSchemes.requiringConfirmation.contains(s) }
        return false
    }
}

public struct StatusService: Sendable {
    public let client: LaunchServicesClient

    public init(client: LaunchServicesClient) {
        self.client = client
    }

    public func status(for profile: Profile) -> [StatusEntry] {
        var installed: [String: Bool] = [:]
        func isInstalled(_ id: String) -> Bool {
            if let cached = installed[id] { return cached }
            let value = client.isInstalled(id)
            installed[id] = value
            return value
        }

        func state(current: String?, desired: String?, known: Bool) -> StatusEntry.State {
            guard let desired else { return .unconfigured }
            guard known else { return .unknownType }
            guard isInstalled(desired) else { return .appMissing }
            return current?.lowercased() == desired.lowercased() ? .matches : .differs
        }

        var entries: [StatusEntry] = []
        for assignment in Resolver.assignments(for: profile) {
            let known = assignment.type.utType != nil
            let current = known ? client.defaultApp(for: assignment.type) : nil
            entries.append(StatusEntry(
                kind: .type(assignment.type),
                current: current,
                desired: assignment.app,
                source: assignment.source.label,
                state: state(current: current, desired: assignment.app, known: known)
            ))
        }
        for scheme in profile.schemes {
            let current = client.defaultApp(forScheme: scheme.scheme)
            entries.append(StatusEntry(
                kind: .scheme(scheme.scheme),
                current: current,
                desired: scheme.app,
                source: "URL Schemes",
                state: state(current: current, desired: scheme.app, known: true)
            ))
        }
        return entries
    }
}
