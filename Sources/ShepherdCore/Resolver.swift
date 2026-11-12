import Foundation

/// The effective app for one type after combining groups and overrides.
public struct Assignment: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        case group(id: UUID, name: String)
        case override

        public var label: String {
            switch self {
            case .group(_, let name): name
            case .override: "Override"
            }
        }
    }

    public let type: TypeRef
    public let app: String?
    public let source: Source
}

/// Several types that resolve to the same UTI but want different apps. Only one can win.
public struct Conflict: Hashable, Sendable, Identifiable {
    public let uti: String
    public let assignments: [Assignment]
    public var id: String { uti }
}

public enum Resolver {
    /// Every type mentioned by a group or override, with its effective app.
    /// Rules: an override beats a group; a group with an app beats one without; otherwise the first group wins.
    public static func assignments(for profile: Profile) -> [Assignment] {
        var byType: [TypeRef: Assignment] = [:]
        var order: [TypeRef] = []

        for group in profile.groups {
            for type in group.items {
                let candidate = Assignment(type: type, app: group.app, source: .group(id: group.id, name: group.name))
                if let existing = byType[type] {
                    if existing.app == nil && group.app != nil { byType[type] = candidate }
                } else {
                    byType[type] = candidate
                    order.append(type)
                }
            }
        }
        for override in profile.overrides {
            if byType[override.type] == nil { order.append(override.type) }
            byType[override.type] = Assignment(type: override.type, app: override.app, source: .override)
        }
        return order.compactMap { byType[$0] }
    }

    /// Finds UTIs that are claimed by more than one app (e.g. `.jpg` → Preview, `.jpeg` → Photoshop).
    public static func conflicts(
        in assignments: [Assignment],
        uti: (TypeRef) -> String? = { $0.resolvedIdentifier }
    ) -> [Conflict] {
        var byUTI: [String: [Assignment]] = [:]
        var order: [String] = []
        for assignment in assignments where assignment.app != nil {
            guard let id = uti(assignment.type) else { continue }
            if byUTI[id] == nil { order.append(id) }
            byUTI[id, default: []].append(assignment)
        }
        return order.compactMap { id in
            let list = byUTI[id]!
            let apps = Set(list.compactMap { $0.app?.lowercased() })
            return apps.count > 1 ? Conflict(uti: id, assignments: list) : nil
        }
    }
}
