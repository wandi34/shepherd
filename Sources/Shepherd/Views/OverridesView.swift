import ShepherdCore
import SwiftUI

struct OverridesView: View {
    @ObservedObject private var model = AppModel.shared
    @State private var newType = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Overrides take priority over group assignments. Use them for single extensions, or for types that are in no group.")
                .foregroundStyle(.secondary)
                .padding()
            Divider()
            if model.profile.overrides.isEmpty {
                ContentUnavailable(symbol: "slider.horizontal.3", title: "No Overrides",
                                   message: "Add a type below, or choose an app for a single type inside a group.")
            } else {
                List {
                    ForEach(model.profile.overrides) { override in
                        row(override)
                    }
                    .onDelete { model.profile.overrides.remove(atOffsets: $0) }
                }
            }
            Divider()
            HStack {
                TypeInputField(text: $newType) { ref in
                    guard model.profile.override(for: ref) == nil else { return }
                    if let app = AppPicker.chooseApplication() {
                        model.profile.setOverride(ref, app: app)
                    }
                }
                Spacer()
                Text("Adding asks for the app").font(.caption).foregroundStyle(.secondary)
            }
            .padding(10)
        }
        .navigationTitle("Overrides")
    }

    private func row(_ override: Override) -> some View {
        let entry = model.entry(for: override.type)
        let group = model.profile.groups.first { $0.items.contains(override.type) }
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(override.type.raw).font(.body.monospaced())
                Text(group.map { "overrides \($0.name)" } ?? (override.type.resolvedIdentifier ?? ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 220, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text("Current").font(.caption).foregroundStyle(.secondary)
                AppLabel(bundleID: entry?.current, placeholder: "None")
            }
            Spacer()
            if let entry { StateBadge(state: entry.state) }
            AppPicker(
                selection: override.app,
                candidates: model.candidates(for: override.type).map { AppCandidate(bundleID: $0, coverage: 1, total: 1) },
                noneLabel: "Remove Override"
            ) { app in
                model.profile.setOverride(override.type, app: app)
            }
            Button {
                model.profile.setOverride(override.type, app: nil)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove override")
        }
        .padding(.vertical, 2)
    }
}

/// Small stand-in for `ContentUnavailableView` (macOS 14+), so the app runs on macOS 13.
struct ContentUnavailable: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 36)).foregroundStyle(.secondary)
            Text(title).font(.title3.bold())
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
