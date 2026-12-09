import ShepherdCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        Form {
            Section("Enforcement") {
                Toggle("Re-apply configuration at login", isOn: $model.settings.enforceAtLogin)
                Text("Installs a background item that restores your defaults when you log in. macOS may ask you to confirm each restored file type; browser changes (http/https) are always skipped. Log: \(LoginAgent.logURL.path)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Watch for apps changing defaults while Shepherd runs", isOn: $model.settings.watchForChanges)
                Toggle("Restore changed defaults automatically (macOS may ask to confirm)", isOn: $model.settings.autoRestore)
                    .disabled(!model.settings.watchForChanges)
            }
            Section("Appearance") {
                Toggle("Show menu bar icon", isOn: $model.settings.showMenuBarIcon)
                Text("When enabled, Shepherd keeps running in the menu bar after its window is closed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Configuration") {
                HStack {
                    Button("Show Configuration Folder") { model.revealConfigFolder() }
                    Button("Import…") { model.importWithPanel() }
                    Menu("Export") {
                        Button("As duti File…") { model.exportWithPanel(asJSON: false) }
                        Button("As JSON Profile…") { model.exportWithPanel(asJSON: true) }
                    }
                    .fixedSize()
                }
                Button("Restore Default Groups…") {
                    let alert = NSAlert()
                    alert.messageText = "Restore the default groups?"
                    alert.informativeText = "Your groups and their app assignments are replaced. Overrides and URL schemes are kept."
                    alert.addButton(withTitle: "Restore")
                    alert.addButton(withTitle: "Cancel")
                    if alert.runModal() == .alertFirstButtonReturn { model.resetGroupsToDefaults() }
                }
            }
            Section("Command Line") {
                Text("The app binary doubles as a CLI. To use it from a terminal:")
                    .font(.caption)
                Text("ln -sf \"\(model.executablePath)\" /usr/local/bin/shepherd")
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Text("Then: shepherd status · shepherd apply · shepherd export · shepherd help")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Text("Shepherd \(ShepherdInfo.version) · MIT License. duti-compatible import/export; duti by Andrew Mortensen is in the public domain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }
}
