import Foundation

public struct ApplyOutcome: Identifiable, Sendable {
    public enum Result: Sendable, Equatable {
        case applied
        case skipped(String)
        case failed(String)
    }

    public let entry: StatusEntry
    public let result: Result
    public var id: String { entry.id }
}

public struct Applier: Sendable {
    public let client: LaunchServicesClient

    public init(client: LaunchServicesClient) {
        self.client = client
    }

    /// Entries whose current default differs from the configuration.
    /// Browser schemes are excluded unless `includeConfirmationSchemes` is set.
    public static func pendingChanges(in status: [StatusEntry], includeConfirmationSchemes: Bool = true) -> [StatusEntry] {
        status.filter { $0.state == .differs && (includeConfirmationSchemes || !$0.requiresConfirmation) }
    }

    /// Applies the given entries one after another. Never throws; every entry gets an outcome.
    public func apply(_ entries: [StatusEntry]) async -> [ApplyOutcome] {
        var outcomes: [ApplyOutcome] = []
        for entry in entries {
            guard let app = entry.desired else {
                outcomes.append(ApplyOutcome(entry: entry, result: .skipped("not configured")))
                continue
            }
            guard client.isInstalled(app) else {
                outcomes.append(ApplyOutcome(entry: entry, result: .skipped("\(app) is not installed")))
                continue
            }
            do {
                switch entry.kind {
                case .type(let type): try await client.setDefault(app: app, for: type)
                case .scheme(let scheme): try await client.setDefault(app: app, forScheme: scheme)
                }
                outcomes.append(ApplyOutcome(entry: entry, result: .applied))
            } catch {
                outcomes.append(ApplyOutcome(entry: entry, result: .failed(error.localizedDescription)))
            }
        }
        return outcomes
    }
}
