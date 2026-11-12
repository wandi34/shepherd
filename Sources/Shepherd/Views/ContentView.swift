import ShepherdCore
import SwiftUI

enum SidebarItem: Hashable {
    case status
    case group(UUID)
    case overrides
    case schemes
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: SidebarItem? = .status

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    Label("Status", systemImage: "list.bullet.rectangle")
                        .badge(model.driftCount)
                        .tag(SidebarItem.status)
                }
                Section("Groups") {
                    ForEach(model.profile.groups) { group in
                        HStack {
                            Label(group.name, systemImage: group.symbol)
                            Spacer()
                            if let app = group.app, let icon = model.catalog.info(for: app).icon {
                                Image(nsImage: icon)
                            }
                        }
                        .tag(SidebarItem.group(group.id))
                        .contextMenu {
                            Button("Delete Group", role: .destructive) { delete(group.id) }
                        }
                    }
                    .onMove { model.profile.groups.move(fromOffsets: $0, toOffset: $1) }
                }
                Section("Fine-tuning") {
                    Label("Overrides", systemImage: "slider.horizontal.3")
                        .badge(model.profile.overrides.count)
                        .tag(SidebarItem.overrides)
                    Label("URL Schemes", systemImage: "link")
                        .tag(SidebarItem.schemes)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button {
                        selection = .group(model.addGroup())
                    } label: {
                        Label("Add Group", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                }
                .padding(8)
            }
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Re-read the current defaults (⌘R)")
                Button {
                    model.showApplySheet = true
                } label: {
                    Label("Apply", systemImage: "checkmark.circle")
                }
                .help("Review and apply pending changes (⌘↩)")
                .disabled(model.driftCount == 0 || model.isApplying)
            }
        }
        .sheet(isPresented: $model.showApplySheet) {
            ApplySheet().environmentObject(model)
        }
        .alert("Shepherd", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: DebugSnapshots.selectNotification)) { note in
            if ["applyrun", "applydone"].contains(note.object as? String) { return }
            model.showApplySheet = false
            switch note.object as? String {
            case "group0": selection = model.profile.groups.first.map { .group($0.id) }
            case "group3": selection = model.profile.groups.dropFirst(3).first.map { .group($0.id) }
            case "overrides": selection = .overrides
            case "schemes": selection = .schemes
            case "apply": selection = .status; model.showApplySheet = true
            default: selection = .status
            }
        }
        #endif
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .status, nil:
            StatusView()
        case .group(let id):
            if let binding = model.groupBinding(id) {
                GroupDetailView(group: binding, onDelete: { delete(id) })
                    .id(id)
            } else {
                StatusView()
            }
        case .overrides:
            OverridesView()
        case .schemes:
            SchemesView()
        }
    }

    private func delete(_ id: UUID) {
        if selection == .group(id) { selection = .status }
        model.deleteGroup(id)
    }
}
