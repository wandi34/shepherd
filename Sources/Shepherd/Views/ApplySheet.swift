import ShepherdCore
import SwiftUI

/// Shows a diff (current → configured) and applies the selected changes.
struct ApplySheet: View {
    @ObservedObject private var model = AppModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var excluded: Set<String> = []
    @State private var finished = false
    @State private var initialized = false

    private var changes: [StatusEntry] { model.pendingChanges() }
    private var problems: [StatusEntry] { model.status.filter { $0.state == .appMissing || $0.state == .unknownType } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(finished ? "Results" : "Apply Changes").font(.title2.bold())

            if finished {
                results
            } else if changes.isEmpty {
                Text("All configured defaults are already in place.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                diff
            }

            if !finished && !problems.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(problems) { entry in
                        Label("\(entry.label): \(entry.state == .appMissing ? "\(entry.desired ?? "") is not installed" : "unknown type"). Skipped.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            if !finished && !changes.isEmpty {
                Text("macOS may show a confirmation dialog for some changes. Declining one keeps the current app and is reported here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if model.isApplying { ProgressView().controlSize(.small); Text("Applying…") }
                Spacer()
                if finished {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Apply \(selected.count) Change\(selected.count == 1 ? "" : "s")") {
                        Task {
                            await model.apply(selected)
                            finished = true
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selected.isEmpty || model.isApplying)
                }
            }
        }
        .padding(20)
        .frame(width: 640, height: 460)
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: DebugSnapshots.selectNotification)) { note in
            switch note.object as? String {
            case "applyrun": Task { await model.apply(selected); finished = true }
            case "applydone": dismiss()
            default: break
            }
        }
        #endif
        .onAppear {
            guard !initialized else { return }
            initialized = true
            // Browser changes trigger a system dialog; let the user opt in explicitly.
            excluded = Set(changes.filter(\.requiresConfirmation).map(\.id))
        }
    }

    private var selected: [StatusEntry] { changes.filter { !excluded.contains($0.id) } }

    private var diff: some View {
        List {
            ForEach(changes) { entry in
                HStack {
                    Toggle("", isOn: Binding(
                        get: { !excluded.contains(entry.id) },
                        set: { if $0 { excluded.remove(entry.id) } else { excluded.insert(entry.id) } }
                    ))
                    .labelsHidden()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.label).font(.body.monospaced())
                        Text(entry.requiresConfirmation ? "macOS will ask for confirmation" : (entry.source ?? ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 170, alignment: .leading)
                    AppLabel(bundleID: entry.current, placeholder: "None")
                        .frame(width: 160, alignment: .leading)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    AppLabel(bundleID: entry.desired)
                    Spacer()
                }
            }
        }
    }

    private var results: some View {
        List(model.lastOutcomes) { outcome in
            HStack {
                switch outcome.result {
                case .applied:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(outcome.entry.label).font(.body.monospaced())
                    Spacer()
                    AppLabel(bundleID: outcome.entry.desired)
                case .skipped(let reason):
                    Image(systemName: "minus.circle").foregroundStyle(.secondary)
                    Text(outcome.entry.label).font(.body.monospaced())
                    Spacer()
                    Text(reason).foregroundStyle(.secondary)
                case .failed(let message):
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                    Text(outcome.entry.label).font(.body.monospaced())
                    Spacer()
                    Text(message).foregroundStyle(.red).lineLimit(2)
                }
            }
        }
    }
}
