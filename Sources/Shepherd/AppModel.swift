import AppKit
import ShepherdCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    static let shared: AppModel = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["SHEPHERD_FAKE_LS"] != nil {
            return AppModel(client: InMemoryWriteClient())
        }
        #endif
        return AppModel()
    }()

    @Published var profile: Profile {
        didSet {
            guard profile != oldValue else { return }
            save()
            candidateCache.removeAll()
            refresh()
        }
    }

    @Published var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            try? store.save(settings)
            if menuBar.isInserted != settings.showMenuBarIcon { menuBar.isInserted = settings.showMenuBarIcon }
            settingsChanged(from: oldValue)
        }
    }

    @Published private(set) var status: [StatusEntry] = []
    @Published private(set) var conflicts: [Conflict] = []
    @Published private(set) var isApplying = false
    @Published private(set) var lastOutcomes: [ApplyOutcome] = []
    @Published var showApplySheet = false
    @Published var errorMessage: String?

    let store: ConfigStore
    let client: LaunchServicesClient
    let catalog = AppCatalog.shared
    let menuBar: MenuBarState
    private let loginAgent = LoginAgent()
    private var watcher: ChangeWatcher?
    private var candidateCache: [TypeRef: [String]] = [:]

    init(store: ConfigStore = ConfigStore(), client: LaunchServicesClient = NSWorkspaceClient()) {
        self.store = store
        self.client = client
        let loadedSettings = store.loadSettings()
        settings = loadedSettings
        menuBar = MenuBarState(isInserted: loadedSettings.showMenuBarIcon)
        do {
            profile = try store.loadProfile()
        } catch {
            profile = .default
            errorMessage = "Could not read \(store.profileURL.path): \(error.localizedDescription). Using the default profile."
        }
        refresh()
        updateWatcher()
        refreshLoginAgentIfNeeded()
    }

    // MARK: Status

    var driftCount: Int { status.filter { $0.state == .differs }.count }

    func refresh() {
        status = StatusService(client: client).status(for: profile)
        conflicts = Resolver.conflicts(in: Resolver.assignments(for: profile))
    }

    func entry(for type: TypeRef) -> StatusEntry? {
        status.first { $0.kind == .type(type) }
    }

    func entry(forScheme scheme: String) -> StatusEntry? {
        status.first { $0.kind == .scheme(scheme) }
    }

    func pendingChanges(includeConfirmationSchemes: Bool = true) -> [StatusEntry] {
        Applier.pendingChanges(in: status, includeConfirmationSchemes: includeConfirmationSchemes)
    }

    // MARK: Applying

    func apply(_ entries: [StatusEntry]) async {
        guard !entries.isEmpty, !isApplying else { return }
        isApplying = true
        lastOutcomes = await Applier(client: client).apply(entries)
        // LaunchServices needs a moment before the new values are visible.
        try? await Task.sleep(for: .milliseconds(600))
        refresh()
        isApplying = false
    }

    // MARK: Candidates

    func candidates(for type: TypeRef) -> [String] {
        if let cached = candidateCache[type] { return cached }
        let list = client.candidateApps(for: type)
        candidateCache[type] = list
        return list
    }

    /// Apps that can open at least one type of the group, ranked by how many types they cover.
    func candidates(for group: FileGroup) -> [AppCandidate] {
        var counts: [String: (id: String, count: Int)] = [:]
        for type in group.items {
            for id in candidates(for: type) {
                counts[id.lowercased(), default: (id, 0)].count += 1
            }
        }
        return counts.values
            .map { AppCandidate(bundleID: $0.id, coverage: $0.count, total: group.items.count) }
            .sorted { ($0.coverage, catalog.name(for: $1.bundleID)) > ($1.coverage, catalog.name(for: $0.bundleID)) }
    }

    func candidates(forScheme scheme: String) -> [AppCandidate] {
        client.candidateApps(forScheme: scheme).map { AppCandidate(bundleID: $0, coverage: 1, total: 1) }
    }

    // MARK: Editing

    func groupBinding(_ id: UUID) -> Binding<FileGroup>? {
        guard profile.groups.contains(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { [weak self] in self?.profile.groups.first { $0.id == id } ?? FileGroup(name: "", items: []) },
            set: { [weak self] newValue in
                guard let self, let index = self.profile.groups.firstIndex(where: { $0.id == id }) else { return }
                self.profile.groups[index] = newValue
            }
        )
    }

    @discardableResult
    func addGroup() -> UUID {
        let group = FileGroup(name: "New Group", items: [])
        profile.groups.append(group)
        return group.id
    }

    func deleteGroup(_ id: UUID) {
        profile.groups.removeAll { $0.id == id }
    }

    func resetGroupsToDefaults() {
        profile.groups = DefaultGroups.make()
    }

    // MARK: Import / export

    func importWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .plainText, UTType(filenameExtension: "duti") ?? .data]
        panel.allowsOtherFileTypes = true
        panel.message = "Choose a duti settings file (merged as overrides) or a Shepherd JSON profile (replaces the configuration)."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        if url.pathExtension.lowercased() == "json" {
            let alert = NSAlert()
            alert.messageText = "Replace the current configuration?"
            alert.informativeText = "Importing a JSON profile replaces all groups, overrides and URL schemes."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            profile = try ProfileFiles.importFile(at: url, into: profile)
        } catch {
            errorMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    func exportWithPanel(asJSON: Bool) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = asJSON ? "shepherd-profile.json" : "shepherd.duti"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ProfileFiles.exportData(profile, asJSON: asJSON).write(to: url, options: .atomic)
        } catch {
            errorMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    // MARK: Misc

    func revealConfigFolder() {
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([store.directory])
    }

    func relaunchFinder() {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").forEach { $0.terminate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
                                               configuration: NSWorkspace.OpenConfiguration())
        }
    }

    var executablePath: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    // MARK: Private

    private func save() {
        do {
            try store.save(profile)
        } catch {
            errorMessage = "Could not save configuration: \(error.localizedDescription)"
        }
    }

    private func settingsChanged(from old: AppSettings) {
        if settings.enforceAtLogin != old.enforceAtLogin {
            do {
                if settings.enforceAtLogin {
                    try loginAgent.install(executablePath: executablePath)
                } else {
                    try loginAgent.uninstall()
                }
            } catch {
                errorMessage = "Could not update the login agent: \(error.localizedDescription)"
            }
        }
        if settings.watchForChanges != old.watchForChanges { updateWatcher() }
        if settings.autoRestore && !old.autoRestore { handleExternalChange() }
    }

    /// Keeps the LaunchAgent pointing at this copy of the app (e.g. after moving it to /Applications).
    private func refreshLoginAgentIfNeeded() {
        guard settings.enforceAtLogin, loginAgent.installedExecutable != executablePath else { return }
        try? loginAgent.install(executablePath: executablePath)
    }

    private func updateWatcher() {
        watcher?.stop()
        watcher = nil
        guard settings.watchForChanges else { return }
        let watcher = ChangeWatcher { [weak self] in self?.handleExternalChange() }
        watcher.start()
        self.watcher = watcher
    }

    private func handleExternalChange() {
        guard !isApplying else { return }
        refresh()
        if settings.autoRestore {
            let pending = pendingChanges(includeConfirmationSchemes: false)
            if !pending.isEmpty { Task { await apply(pending) } }
        }
    }
}

struct AppCandidate: Identifiable, Hashable {
    let bundleID: String
    let coverage: Int
    let total: Int
    var id: String { bundleID }
}

/// Caches display names and icons of applications by bundle identifier.
@MainActor
final class AppCatalog {
    static let shared = AppCatalog()

    struct Info {
        let name: String
        let url: URL?
        let icon: NSImage?
    }

    private var cache: [String: Info] = [:]

    func info(for bundleID: String) -> Info {
        if let cached = cache[bundleID] { return cached }
        let info: Info
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            info = Info(name: name, url: url, icon: icon)
        } else {
            info = Info(name: bundleID, url: nil, icon: nil)
        }
        cache[bundleID] = info
        return info
    }

    func name(for bundleID: String) -> String { info(for: bundleID).name }
}
