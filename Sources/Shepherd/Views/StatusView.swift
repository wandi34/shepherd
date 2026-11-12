import ShepherdCore
import SwiftUI

struct StatusView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case configured = "Configured"
        case differs = "Differs"
        case all = "All"
        var id: String { rawValue }
    }

    @ObservedObject private var model = AppModel.shared
    @State private var filter: Filter = .configured
    @State private var search = ""

    private var rows: [StatusEntry] {
        model.status.filter { entry in
            let passesFilter = switch filter {
            case .configured: entry.state != .unconfigured
            case .differs: entry.state == .differs || entry.state == .appMissing || entry.state == .unknownType
            case .all: true
            }
            guard passesFilter else { return false }
            guard !search.isEmpty else { return true }
            let haystack = [entry.label, entry.detail, entry.source ?? "",
                            entry.current.map(model.catalog.name(for:)) ?? "",
                            entry.desired.map(model.catalog.name(for:)) ?? ""]
            return haystack.contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !model.conflicts.isEmpty {
                ConflictBanner(conflicts: model.conflicts)
            }
            Table(rows) {
                TableColumn("Type") { entry in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.label).font(.body.monospaced())
                        Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .width(min: 110, ideal: 150)
                TableColumn("Source") { entry in
                    Text(entry.source ?? "").foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 110)
                TableColumn("Current App") { entry in
                    AppLabel(bundleID: entry.current, placeholder: "None")
                }
                .width(min: 110, ideal: 150)
                TableColumn("Configured App") { entry in
                    AppLabel(bundleID: entry.desired, placeholder: "—")
                }
                .width(min: 110, ideal: 150)
                TableColumn("State") { entry in
                    StateBadge(state: entry.state)
                }
                .width(min: 100, ideal: 115)
            }
            Divider()
            footer
        }
        .navigationTitle("Status")
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: DebugSnapshots.selectNotification)) { note in
            if note.object as? String == "filterdiffers" { filter = .differs }
        }
        #endif
        .searchable(text: $search, placement: .toolbar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private var footer: some View {
        HStack {
            let configured = model.status.filter { $0.state != .unconfigured }.count
            Text("\(configured) configured · \(model.driftCount) differ")
                .foregroundStyle(.secondary)
            Spacer()
            if model.isApplying { ProgressView().controlSize(.small) }
            Button("Apply Changes…") { model.showApplySheet = true }
                .disabled(model.driftCount == 0 || model.isApplying)
        }
        .padding(10)
    }
}

struct ConflictBanner: View {
    @ObservedObject private var model = AppModel.shared
    let conflicts: [Conflict]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Conflicting assignments", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            ForEach(conflicts) { conflict in
                let parts = conflict.assignments.map { "\($0.type.raw) → \(model.catalog.name(for: $0.app ?? "")) (\($0.source.label))" }
                Text("\(conflict.uti): \(parts.joined(separator: ", ")). These share one file type, so only one app can win.")
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.orange.opacity(0.1))
    }
}
