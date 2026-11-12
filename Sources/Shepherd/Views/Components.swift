import AppKit
import ShepherdCore
import SwiftUI

/// App icon + name for a bundle identifier.
struct AppLabel: View {
    @EnvironmentObject private var model: AppModel
    let bundleID: String?
    var placeholder = "—"

    var body: some View {
        if let bundleID {
            let info = model.catalog.info(for: bundleID)
            HStack(spacing: 6) {
                if let icon = info.icon {
                    Image(nsImage: icon)
                } else {
                    Image(systemName: "questionmark.app.dashed").foregroundStyle(.secondary)
                }
                Text(info.name).lineLimit(1)
            }
            .help(bundleID)
        } else {
            Text(placeholder).foregroundStyle(.secondary)
        }
    }
}

struct StateBadge: View {
    let state: StatusEntry.State

    var body: some View {
        Label(state.label, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .foregroundStyle(color)
    }

    private var symbol: String {
        switch state {
        case .matches: "checkmark.circle.fill"
        case .differs: "exclamationmark.circle.fill"
        case .unconfigured: "circle.dashed"
        case .appMissing: "xmark.octagon.fill"
        case .unknownType: "questionmark.circle.fill"
        }
    }

    private var color: Color {
        switch state {
        case .matches: .green
        case .differs: .orange
        case .unconfigured: .secondary
        case .appMissing, .unknownType: .red
        }
    }
}

/// A menu that lets the user choose an application.
struct AppPicker: View {
    @EnvironmentObject private var model: AppModel
    let selection: String?
    let candidates: [AppCandidate]
    var noneLabel = "Not configured"
    var placeholder = "Choose App…"
    let onSelect: (String?) -> Void

    var body: some View {
        Menu {
            Button(noneLabel) { onSelect(nil) }
            if !candidates.isEmpty {
                Divider()
                ForEach(candidates) { candidate in
                    Button {
                        onSelect(candidate.bundleID)
                    } label: {
                        let info = model.catalog.info(for: candidate.bundleID)
                        if let icon = info.icon {
                            Image(nsImage: icon)
                        }
                        Text(candidate.total > 1
                             ? "\(info.name)  (\(candidate.coverage)/\(candidate.total))"
                             : info.name)
                    }
                }
            }
            Divider()
            Button("Other…") {
                if let id = Self.chooseApplication() { onSelect(id) }
            }
        } label: {
            if let selection {
                AppLabel(bundleID: selection)
            } else {
                Text(placeholder)
            }
        }
        .fixedSize()
    }

    /// Lets the user pick any application bundle and returns its bundle identifier.
    @MainActor
    static func chooseApplication() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}

/// A text field that accepts `.ext` or a UTI and shows how it resolves.
struct TypeInputField: View {
    @Binding var text: String
    var prompt = ".ext or UTI"
    let onSubmit: (TypeRef) -> Void

    var body: some View {
        HStack {
            TextField(prompt, text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
                .onSubmit(submit)
            if let ref = TypeRef(text), !text.isEmpty {
                if let id = ref.resolvedIdentifier {
                    Text(ref.isDynamic ? "no registered type" : id)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("unknown UTI").font(.caption).foregroundStyle(.red)
                }
            }
            Button("Add", action: submit)
                .disabled(TypeRef(text)?.utType == nil)
        }
    }

    private func submit() {
        guard let ref = TypeRef(text), ref.utType != nil else { return }
        onSubmit(ref)
        text = ""
    }
}
