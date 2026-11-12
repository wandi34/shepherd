import AppKit
import ShepherdCore
import SwiftUI

struct ShepherdApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // The App body deliberately does NOT observe AppModel: re-evaluating every scene on each model
    // change re-enters SwiftUI's scene update and overflows the stack. Only the tiny menu-bar state is observed.
    private let model: AppModel
    @ObservedObject private var menuBar: MenuBarState

    init() {
        model = AppModel.shared
        menuBar = AppModel.shared.menuBar
    }

    var body: some Scene {
        Window("Shepherd", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 860, minHeight: 520)
        }
        .commands { ShepherdCommands(model: model) }

        Settings {
            SettingsView()
                .environmentObject(model)
        }

        MenuBarExtra(isInserted: Binding(
            get: { menuBar.isInserted },
            set: { [model] in model.settings.showMenuBarIcon = $0 }
        )) {
            MenuBarContent()
                .environmentObject(model)
        } label: {
            MenuBarLabel(model: model)
        }
    }
}

/// Observed by the App body; changes only when the menu bar icon is toggled.
@MainActor
final class MenuBarState: ObservableObject {
    @Published var isInserted: Bool

    init(isInserted: Bool) {
        self.isInserted = isInserted
    }
}

struct MenuBarLabel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Image(systemName: model.driftCount > 0 ? "exclamationmark.triangle" : "checkmark.seal")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        DebugSnapshots.runIfRequested()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the menu bar if the icon is enabled.
        !ConfigStore().loadSettings().showMenuBarIcon
    }
}

struct ShepherdCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Import…") { model.importWithPanel() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Menu("Export") {
                Button("As duti File…") { model.exportWithPanel(asJSON: false) }
                Button("As JSON Profile…") { model.exportWithPanel(asJSON: true) }
            }
        }
        CommandMenu("Defaults") {
            Button("Refresh") { model.refresh() }
                .keyboardShortcut("r")
            Button("Apply Changes…") { model.showApplySheet = true }
                .keyboardShortcut(.return, modifiers: .command)
            Divider()
            Button("Relaunch Finder") { model.relaunchFinder() }
        }
    }
}

struct MenuBarContent: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if model.driftCount == 0 {
            Text("All configured defaults are in place")
        } else {
            Text("\(model.driftCount) default\(model.driftCount == 1 ? "" : "s") differ from your configuration")
            Button("Restore Now") {
                Task { await model.apply(model.pendingChanges(includeConfirmationSchemes: false)) }
            }
        }
        Divider()
        Button("Open Shepherd…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Refresh") { model.refresh() }
        Divider()
        Button("Quit Shepherd") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
