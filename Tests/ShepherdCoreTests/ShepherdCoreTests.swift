import Foundation
import Testing
@testable import ShepherdCore

// Literal convenience for tests only (the library keeps TypeRef's initializer failable).
extension TypeRef: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = TypeRef(value)! }
}

/// Calls the failable initializer even for literals.
func parse(_ string: String) -> TypeRef? { TypeRef(string) }

// MARK: - Mock

final class MockClient: LaunchServicesClient, @unchecked Sendable {
    var defaults: [String: String] = [:]          // type raw / "scheme:x" → bundle id
    var installed: Set<String> = []
    var failing: Set<String> = []
    private(set) var setCalls: [String] = []

    func defaultApp(for type: TypeRef) -> String? { defaults[type.raw] }
    func candidateApps(for type: TypeRef) -> [String] { Array(installed).sorted() }
    func defaultApp(forScheme scheme: String) -> String? { defaults["scheme:\(scheme)"] }
    func candidateApps(forScheme scheme: String) -> [String] { Array(installed).sorted() }
    func appURL(for bundleID: String) -> URL? {
        installed.contains(bundleID) ? URL(fileURLWithPath: "/Applications/\(bundleID).app") : nil
    }
    func setDefault(app bundleID: String, for type: TypeRef) async throws {
        if failing.contains(type.raw) { throw ShepherdError.unknownType(type.raw) }
        setCalls.append("\(type.raw)=\(bundleID)")
        defaults[type.raw] = bundleID
    }
    func setDefault(app bundleID: String, forScheme scheme: String) async throws {
        setCalls.append("scheme:\(scheme)=\(bundleID)")
        defaults["scheme:\(scheme)"] = bundleID
    }
}

// MARK: - TypeRef

@Suite struct TypeRefTests {
    @Test func parsesExtensionsAndUTIs() {
        #expect(parse(".MD")?.raw == ".md")
        #expect(parse("md")?.raw == ".md")
        #expect(parse("public.jpeg")?.raw == "public.jpeg")
        #expect(parse("public.jpeg")?.isExtension == false)
        #expect(parse(" .txt ")?.fileExtension == "txt")
    }

    @Test func rejectsInvalidInput() {
        #expect(parse("") == nil)
        #expect(parse(".") == nil)
        #expect(parse("..x") == nil)
        #expect(parse("a b") == nil)
        #expect(parse("a/b") == nil)
    }

    @Test func resolvesTypes() {
        #expect(parse(".jpg")?.resolvedIdentifier == "public.jpeg")
        #expect(parse(".zzqqxx")?.isDynamic == true)
        #expect(parse("com.example.does-not-exist")?.utType == nil)
    }

    @Test func roundTripsThroughJSON() throws {
        let refs: [TypeRef] = [".md", "public.png"]
        let decoded = try JSONDecoder().decode([TypeRef].self, from: JSONEncoder().encode(refs))
        #expect(decoded == refs)
    }

    @Test func normalizesSchemes() {
        #expect(URLSchemes.normalize("HTTP") == "http")
        #expect(URLSchemes.normalize("mailto:") == "mailto")
        #expect(URLSchemes.normalize("ftp://") == "ftp")
        #expect(URLSchemes.normalize("x-man-page") == "x-man-page")
        #expect(URLSchemes.normalize("1abc") == nil)
        #expect(URLSchemes.normalize("a b") == nil)
    }
}

// MARK: - Resolver

@Suite struct ResolverTests {
    @Test func overrideBeatsGroup() {
        var profile = Profile(groups: [FileGroup(name: "Text", items: [".txt", ".md"], app: "com.a")])
        profile.setOverride(".md", app: "com.b")
        let result = Dictionary(uniqueKeysWithValues: Resolver.assignments(for: profile).map { ($0.type.raw, $0) })
        #expect(result[".txt"]?.app == "com.a")
        #expect(result[".md"]?.app == "com.b")
        #expect(result[".md"]?.source == .override)
    }

    @Test func overrideForUngroupedTypeIsIncluded() {
        var profile = Profile()
        profile.setOverride(".toml", app: "com.c")
        #expect(Resolver.assignments(for: profile).map(\.type.raw) == [".toml"])
    }

    @Test func groupWithAppBeatsGroupWithout() {
        let profile = Profile(groups: [
            FileGroup(name: "A", items: [".json"]),
            FileGroup(name: "B", items: [".json"], app: "com.b"),
            FileGroup(name: "C", items: [".json"], app: "com.c"),
        ])
        let assignments = Resolver.assignments(for: profile)
        #expect(assignments.count == 1)
        #expect(assignments[0].app == "com.b")
    }

    @Test func detectsConflictsOnSharedUTI() {
        var profile = Profile(groups: [FileGroup(name: "Images", items: [".jpg", ".jpeg"], app: "com.preview")])
        profile.setOverride(".jpg", app: "com.other")
        let conflicts = Resolver.conflicts(in: Resolver.assignments(for: profile))
        #expect(conflicts.count == 1)
        #expect(conflicts[0].uti == "public.jpeg")
    }

    @Test func sameAppOnSharedUTIIsNoConflict() {
        let profile = Profile(groups: [FileGroup(name: "Images", items: [".jpg", ".jpeg"], app: "com.preview")])
        #expect(Resolver.conflicts(in: Resolver.assignments(for: profile)).isEmpty)
    }
}

// MARK: - Status & Apply

@Suite struct StatusAndApplyTests {
    func makeProfile() -> Profile {
        var profile = Profile(
            groups: [FileGroup(name: "Text", items: [".txt", ".md", ".log"], app: "com.editor")],
            schemes: [SchemeAssignment(scheme: "https", app: "com.browser"), SchemeAssignment(scheme: "mailto")]
        )
        profile.setOverride(".log", app: "com.gone")
        return profile
    }

    func makeClient() -> MockClient {
        let client = MockClient()
        client.installed = ["com.editor", "com.browser", "com.textedit"]
        client.defaults = [".txt": "com.editor", ".md": "com.textedit", "scheme:https": "com.safari"]
        return client
    }

    @Test func computesStates() {
        let status = StatusService(client: makeClient()).status(for: makeProfile())
        let states = Dictionary(uniqueKeysWithValues: status.map { ($0.label, $0.state) })
        #expect(states[".txt"] == .matches)
        #expect(states[".md"] == .differs)
        #expect(states[".log"] == .appMissing)
        #expect(states["https:"] == .differs)
        #expect(states["mailto:"] == .unconfigured)
    }

    @Test func pendingChangesCanExcludeBrowsers() {
        let status = StatusService(client: makeClient()).status(for: makeProfile())
        #expect(Applier.pendingChanges(in: status).map(\.label).sorted() == [".md", "https:"])
        #expect(Applier.pendingChanges(in: status, includeConfirmationSchemes: false).map(\.label) == [".md"])
    }

    @Test func appliesAndReportsOutcomes() async {
        let client = makeClient()
        client.failing = [".md"]
        let status = StatusService(client: client).status(for: makeProfile())
        let outcomes = await Applier(client: client).apply(status.filter { $0.state != .matches })
        let results = Dictionary(uniqueKeysWithValues: outcomes.map { ($0.entry.label, $0.result) })
        #expect(results["https:"] == .applied)
        #expect({ if case .failed = results[".md"] { true } else { false } }())
        #expect({ if case .skipped = results[".log"] { true } else { false } }())
        #expect({ if case .skipped = results["mailto:"] { true } else { false } }())
        #expect(client.setCalls == ["scheme:https=com.browser"])
    }
}

// MARK: - duti format

@Suite struct DutiFormatTests {
    @Test func parsesAllLineKinds() throws {
        let text = """
        # comment
        com.apple.Preview   public.jpeg   all
        com.apple.TextEdit  .txt          viewer   # trailing comment

        org.mozilla.firefox http
        """
        let entries = try DutiFormat.parse(text)
        #expect(entries == [
            .type(app: "com.apple.Preview", type: "public.jpeg"),
            .type(app: "com.apple.TextEdit", type: ".txt"),
            .scheme(app: "org.mozilla.firefox", scheme: "http"),
        ])
    }

    @Test func reportsLineNumbers() {
        #expect(throws: ShepherdError.parse(line: 2, message: "unknown role 'sometimes'")) {
            try DutiFormat.parse("com.a .txt all\ncom.a .md sometimes")
        }
        #expect(throws: ShepherdError.parse(line: 1, message: "expected 2 or 3 fields, found 1")) {
            try DutiFormat.parse("com.a")
        }
    }

    @Test func mergesIntoProfile() throws {
        var profile = Profile(schemes: [SchemeAssignment(scheme: "http")])
        DutiFormat.merge(try DutiFormat.parse("com.x .md all\ncom.y http\ncom.z ftp"), into: &profile)
        #expect(profile.override(for: ".md")?.app == "com.x")
        #expect(profile.schemes.map(\.scheme) == ["http", "ftp"])
        #expect(profile.schemes.first?.app == "com.y")
    }

    @Test func exportRoundTrips() throws {
        var profile = Profile(
            groups: [FileGroup(name: "Text", items: [".txt", ".md"], app: "com.editor"), FileGroup(name: "Empty", items: [".zip"])],
            schemes: [SchemeAssignment(scheme: "mailto", app: "com.mail"), SchemeAssignment(scheme: "http")]
        )
        profile.setOverride(".md", app: "com.other")
        let entries = try DutiFormat.parse(DutiFormat.export(profile))
        #expect(Set(entries) == [
            .type(app: "com.editor", type: ".txt"),
            .type(app: "com.other", type: ".md"),
            .scheme(app: "com.mail", scheme: "mailto"),
        ])
    }
}

// MARK: - Persistence

@Suite struct ConfigStoreTests {
    func tempStore() -> ConfigStore {
        ConfigStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("shepherd-tests-\(UUID().uuidString)"))
    }

    @Test func returnsDefaultProfileWhenMissing() throws {
        let profile = try tempStore().loadProfile()
        #expect(profile.groups.count == DefaultGroups.make().count)
        #expect(profile.schemes.map(\.scheme) == ["http", "https", "mailto"])
    }

    @Test func savesAndLoadsProfileAndSettings() throws {
        let store = tempStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        var profile = Profile.default
        profile.groups[0].app = "com.apple.Preview"
        profile.setOverride(".md", app: "com.x")
        try store.save(profile)
        #expect(try store.loadProfile() == profile)

        var settings = AppSettings()
        settings.enforceAtLogin = true
        try store.save(settings)
        #expect(store.loadSettings() == settings)
    }

    @Test func settingsToleratesMissingKeys() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"autoRestore": true}"#.utf8))
        #expect(settings.autoRestore)
        #expect(settings.showMenuBarIcon)
    }

    @Test func importsBothFormats() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shepherd-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let duti = dir.appendingPathComponent("a.duti")
        try "com.x .md all\n".write(to: duti, atomically: true, encoding: .utf8)
        #expect(try ProfileFiles.importFile(at: duti, into: Profile()).override(for: ".md")?.app == "com.x")

        let json = dir.appendingPathComponent("p.json")
        let original = Profile(groups: [FileGroup(name: "G", items: [".txt"], app: "com.y")])
        try ConfigStore.encode(original).write(to: json)
        #expect(try ProfileFiles.importFile(at: json, into: Profile.default) == original)

        #expect(throws: ShepherdError.unsupportedFile("x.pdf")) {
            try ProfileFiles.importFile(at: dir.appendingPathComponent("x.pdf"), into: Profile())
        }
    }

    @Test func loginAgentWritesPlist() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shepherd-agent-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let agent = LoginAgent(directory: dir)
        try agent.install(executablePath: "/Applications/Shepherd.app/Contents/MacOS/Shepherd")
        #expect(agent.isInstalled)
        #expect(agent.installedExecutable == "/Applications/Shepherd.app/Contents/MacOS/Shepherd")
        let args = agent.plist(executablePath: "/x")["ProgramArguments"] as? [String]
        #expect(args == ["/x", "apply", "--headless"])
    }
}

// MARK: - CLI

@Suite struct CLITests {
    final class Output: @unchecked Sendable {
        var lines: [String] = []
        let lock = NSLock()
        func append(_ s: String) { lock.lock(); lines.append(s); lock.unlock() }
        var text: String { lines.joined(separator: "\n") }
    }

    func makeCLI(client: MockClient, store: ConfigStore, out: Output) -> CLI {
        CLI(store: store, client: client, loginAgent: LoginAgent(directory: store.directory.appendingPathComponent("agents")),
            executablePath: "/x/Shepherd", output: { out.append($0) }, errorOutput: { out.append($0) })
    }

    func setup() throws -> (MockClient, ConfigStore) {
        let store = ConfigStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("shepherd-cli-\(UUID().uuidString)"))
        try store.save(Profile(groups: [FileGroup(name: "Text", items: [".md"], app: "com.editor")],
                               schemes: [SchemeAssignment(scheme: "http", app: "com.browser")]))
        let client = MockClient()
        client.installed = ["com.editor", "com.browser"]
        client.defaults = [".md": "com.textedit", "scheme:http": "com.safari"]
        return (client, store)
    }

    @Test func recognizesCommands() {
        #expect(CLI.handles(["status"]))
        #expect(!CLI.handles([]))
        #expect(!CLI.handles(["-NSDocumentRevisionsDebugMode", "YES"]))
    }

    @Test func applySkipsBrowsersByDefault() async throws {
        let (client, store) = try setup()
        let out = Output()
        #expect(await makeCLI(client: client, store: store, out: out).run(["apply"]) == 0)
        #expect(client.setCalls == [".md=com.editor"])
        #expect(out.text.contains("needs confirmation"))
    }

    @Test func dryRunChangesNothing() async throws {
        let (client, store) = try setup()
        let out = Output()
        #expect(await makeCLI(client: client, store: store, out: out).run(["apply", "--dry-run", "--include-browsers"]) == 0)
        #expect(client.setCalls.isEmpty)
        #expect(out.text.contains("would set .md"))
        #expect(out.text.contains("would set http:"))
    }

    @Test func headlessRespectsSetting() async throws {
        let (client, store) = try setup()
        let out = Output()
        let cli = makeCLI(client: client, store: store, out: out)
        #expect(await cli.run(["apply", "--headless"]) == 0)
        #expect(client.setCalls.isEmpty)

        #expect(await cli.run(["login", "enable"]) == 0)
        #expect(await cli.run(["apply", "--headless"]) == 0)
        #expect(client.setCalls == [".md=com.editor"])
    }

    @Test func rejectsUnknownOptions() async throws {
        let (client, store) = try setup()
        #expect(await makeCLI(client: client, store: store, out: Output()).run(["status", "--bogus"]) == 64)
    }
}
