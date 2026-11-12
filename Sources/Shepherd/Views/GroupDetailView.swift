import ShepherdCore
import SwiftUI

struct GroupDetailView: View {
    @ObservedObject private var model = AppModel.shared
    @Binding var group: FileGroup
    let onDelete: () -> Void
    @State private var newItem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding()
            Divider()
            List {
                ForEach(group.items, id: \.self) { type in
                    ItemRow(type: type, groupApp: group.app)
                        .contextMenu {
                            Button("Remove from Group", role: .destructive) { remove(type) }
                        }
                }
                .onDelete { group.items.remove(atOffsets: $0) }
            }
            Divider()
            HStack {
                TypeInputField(text: $newItem) { ref in
                    if !group.items.contains(ref) { group.items.append(ref) }
                }
                Spacer()
                Text("Right-click a type to remove it").font(.caption).foregroundStyle(.secondary)
            }
            .padding(10)
        }
        .navigationTitle(group.name)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Menu {
                ForEach(DefaultGroups.symbols, id: \.self) { symbol in
                    Button { group.symbol = symbol } label: { Image(systemName: symbol) }
                }
            } label: {
                Image(systemName: group.symbol).font(.title2)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            TextField("Group name", text: $group.name)
                .textFieldStyle(.plain)
                .font(.title2.bold())

            Spacer()

            Text("Open with").foregroundStyle(.secondary)
            AppPicker(selection: group.app, candidates: model.candidates(for: group)) { app in
                group.app = app
            }

            Menu {
                Button("Delete Group", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func remove(_ type: TypeRef) {
        group.items.removeAll { $0 == type }
    }
}

/// One type in a group: its current default and an optional per-type override.
private struct ItemRow: View {
    @ObservedObject private var model = AppModel.shared
    let type: TypeRef
    let groupApp: String?

    var body: some View {
        let entry = model.entry(for: type)
        let override = model.profile.override(for: type)
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(type.raw).font(.body.monospaced())
                Text(type.isDynamic ? "no registered type" : (type.resolvedIdentifier ?? "unknown type"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 220, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text("Current").font(.caption).foregroundStyle(.secondary)
                AppLabel(bundleID: entry?.current ?? model.client.defaultApp(for: type), placeholder: "None")
            }
            .frame(width: 190, alignment: .leading)

            Spacer()

            if let entry, entry.state != .unconfigured {
                StateBadge(state: entry.state)
            }

            AppPicker(
                selection: override?.app,
                candidates: model.candidates(for: type).map { AppCandidate(bundleID: $0, coverage: 1, total: 1) },
                noneLabel: "Use Group App",
                placeholder: "Group App"
            ) { app in
                model.profile.setOverride(type, app: app)
            }
            .help(override == nil ? "Uses the group's app. Choose an app to override it for \(type.raw) only." : "Overridden for \(type.raw)")
        }
        .padding(.vertical, 2)
    }
}
