import ShepherdCore
import SwiftUI

struct SchemesView: View {
    @ObservedObject private var model = AppModel.shared
    @State private var newScheme = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("URL schemes decide which app opens links. macOS asks for confirmation when the browser (http/https) changes, so those are never changed silently at login.")
                .foregroundStyle(.secondary)
                .padding()
            Divider()
            List {
                ForEach(model.profile.schemes) { assignment in
                    row(assignment)
                }
                .onDelete { model.profile.schemes.remove(atOffsets: $0) }
            }
            Divider()
            HStack {
                TextField("Scheme, e.g. ftp", text: $newScheme)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(normalized == nil)
                Spacer()
            }
            .padding(10)
        }
        .navigationTitle("URL Schemes")
    }

    private var normalized: String? {
        guard let scheme = URLSchemes.normalize(newScheme),
              !model.profile.schemes.contains(where: { $0.scheme == scheme }) else { return nil }
        return scheme
    }

    private func add() {
        guard let scheme = normalized else { return }
        model.profile.setScheme(scheme, app: nil)
        newScheme = ""
    }

    private func row(_ assignment: SchemeAssignment) -> some View {
        let entry = model.entry(forScheme: assignment.scheme)
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(assignment.scheme):").font(.body.monospaced())
                if URLSchemes.requiringConfirmation.contains(assignment.scheme) {
                    Text("macOS asks for confirmation").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 220, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text("Current").font(.caption).foregroundStyle(.secondary)
                AppLabel(bundleID: entry?.current, placeholder: "None")
            }
            Spacer()
            if let entry, entry.state != .unconfigured { StateBadge(state: entry.state) }
            AppPicker(selection: assignment.app, candidates: model.candidates(forScheme: assignment.scheme)) { app in
                model.profile.setScheme(assignment.scheme, app: app)
                // Browsers handle both; keep them in sync.
                if let partner = ["http": "https", "https": "http"][assignment.scheme],
                   model.profile.schemes.contains(where: { $0.scheme == partner }) {
                    model.profile.setScheme(partner, app: app)
                }
            }
            Button {
                model.profile.schemes.removeAll { $0.id == assignment.id }
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Stop managing this scheme")
        }
        .padding(.vertical, 2)
    }
}
