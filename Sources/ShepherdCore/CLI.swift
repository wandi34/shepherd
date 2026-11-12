import Foundation

/// Command-line interface. The same binary runs the GUI when started without a known command.
public struct CLI: Sendable {
    public static let commands: Set<String> = ["status", "apply", "import", "export", "login", "help", "--help", "-h", "--version", "version"]

    public static func handles(_ arguments: [String]) -> Bool {
        guard let first = arguments.first else { return false }
        return commands.contains(first)
    }

    let store: ConfigStore
    let client: LaunchServicesClient
    let loginAgent: LoginAgent
    let executablePath: String
    let output: @Sendable (String) -> Void
    let errorOutput: @Sendable (String) -> Void

    public init(
        store: ConfigStore = ConfigStore(),
        client: LaunchServicesClient = NSWorkspaceClient(),
        loginAgent: LoginAgent = LoginAgent(),
        executablePath: String = Bundle.main.executablePath ?? CommandLine.arguments[0],
        output: @escaping @Sendable (String) -> Void = { print($0) },
        errorOutput: @escaping @Sendable (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
    ) {
        self.store = store
        self.client = client
        self.loginAgent = loginAgent
        self.executablePath = executablePath
        self.output = output
        self.errorOutput = errorOutput
    }

    /// Runs a command and returns the process exit code.
    public func run(_ arguments: [String]) async -> Int32 {
        var args = arguments
        let command = args.isEmpty ? "help" : args.removeFirst()
        do {
            switch command {
            case "status": return try status(args)
            case "apply": return try await apply(args)
            case "import": return try importFile(args)
            case "export": return try export(args)
            case "login": return try login(args)
            case "--version", "version": output("Shepherd \(ShepherdInfo.version)"); return 0
            default: output(Self.usage); return command == "help" || command == "--help" || command == "-h" ? 0 : 64
            }
        } catch let error as UsageError {
            errorOutput("error: \(error.message)\n\n\(Self.usage)")
            return 64
        } catch {
            errorOutput("error: \(error.localizedDescription)")
            return 1
        }
    }

    struct UsageError: Error { let message: String }

    public static let usage = """
    Usage: shepherd <command> [options]

    Commands:
      status [--all] [--json]          Show configured vs. current default apps
                                       (--all also lists unconfigured types)
      apply [--dry-run] [--include-browsers] [--headless]
                                       Apply the configuration. http/https are skipped
                                       unless --include-browsers (macOS asks to confirm).
                                       --headless: login mode, only runs if enabled in settings
      import <file.duti|file.json>     Merge a duti file or replace with a JSON profile
      export [--json] [-o <file>]      Print the effective configuration (duti format by default)
      login enable|disable|status      Manage re-applying the configuration at login
      help, --version

    Without a command, the graphical app starts.
    Configuration: ~/Library/Application Support/Shepherd/
    """

    // MARK: Commands

    private func status(_ args: [String]) throws -> Int32 {
        let flags = try Flags(args, allowed: ["--all", "--json"])
        let entries = StatusService(client: client).status(for: try store.loadProfile())
            .filter { flags.has("--all") || $0.state != .unconfigured }

        if flags.has("--json") {
            let rows = entries.map { e in
                ["type": e.label, "uti": e.detail, "current": e.current ?? "", "desired": e.desired ?? "",
                 "source": e.source ?? "", "state": e.state.rawValue]
            }
            output(String(decoding: try ConfigStore.encode(rows), as: UTF8.self))
        } else if entries.isEmpty {
            output("Nothing configured yet. Open the app or run `shepherd import <file>`.")
        } else {
            let typeWidth = min(entries.map(\.label.count).max() ?? 0, 28)
            let currentWidth = min(entries.map { ($0.current ?? "—").count }.max() ?? 0, 36)
            for e in entries {
                let marker = switch e.state {
                case .matches: "✓"
                case .differs: "≠"
                case .unconfigured: "·"
                case .appMissing, .unknownType: "!"
                }
                let current = (e.current ?? "—").padding(toLength: currentWidth, withPad: " ", startingAt: 0)
                let label = e.label.padding(toLength: typeWidth, withPad: " ", startingAt: 0)
                var line = "\(marker) \(label)  \(current)"
                if e.state != .matches, e.state != .unconfigured { line += "  → \(e.desired ?? "—")  (\(e.state.label))" }
                output(line)
            }
            let differing = entries.filter { $0.state == .differs }.count
            output("\n\(entries.count) entries, \(differing) differ.")
        }
        return 0
    }

    private func apply(_ args: [String]) async throws -> Int32 {
        let flags = try Flags(args, allowed: ["--dry-run", "--include-browsers", "--headless"])
        let headless = flags.has("--headless")
        let log: (String) -> Void = headless
            ? { [output] in output("[\(ISO8601DateFormatter().string(from: Date()))] \($0)") }
            : { [output] in output($0) }

        if headless && !store.loadSettings().enforceAtLogin {
            log("Enforcing at login is disabled in settings; nothing to do.")
            return 0
        }

        let status = StatusService(client: client).status(for: try store.loadProfile())
        let includeBrowsers = flags.has("--include-browsers")
        let pending = Applier.pendingChanges(in: status, includeConfirmationSchemes: includeBrowsers)

        for entry in status where entry.state == .appMissing {
            log("! \(entry.label): \(entry.desired ?? "") is not installed, skipped")
        }
        for entry in status where entry.state == .differs && entry.requiresConfirmation && !includeBrowsers {
            log("! \(entry.label): needs confirmation by macOS, skipped (use --include-browsers)")
        }
        guard !pending.isEmpty else {
            log("All configured defaults are already in place.")
            return 0
        }
        if flags.has("--dry-run") {
            for e in pending { log("would set \(e.label): \(e.current ?? "—") → \(e.desired ?? "—")") }
            return 0
        }

        let outcomes = await Applier(client: client).apply(pending)
        var failures = 0
        for outcome in outcomes {
            switch outcome.result {
            case .applied: log("✓ \(outcome.entry.label) → \(outcome.entry.desired ?? "")")
            case .skipped(let reason): log("- \(outcome.entry.label): skipped, \(reason)")
            case .failed(let message): failures += 1; log("✗ \(outcome.entry.label): \(message)")
            }
        }
        log("Applied \(outcomes.filter { $0.result == .applied }.count) of \(outcomes.count) changes.")
        return failures == 0 ? 0 : 1
    }

    private func importFile(_ args: [String]) throws -> Int32 {
        guard args.count == 1 else { throw UsageError(message: "import expects exactly one file") }
        let url = URL(fileURLWithPath: (args[0] as NSString).expandingTildeInPath)
        let profile = try ProfileFiles.importFile(at: url, into: try store.loadProfile())
        try store.save(profile)
        output("Imported \(url.lastPathComponent). Run `shepherd apply` to activate it.")
        return 0
    }

    private func export(_ args: [String]) throws -> Int32 {
        var args = args
        var outputPath: String?
        if let index = args.firstIndex(where: { $0 == "-o" || $0 == "--output" }) {
            guard index + 1 < args.count else { throw UsageError(message: "-o needs a file name") }
            outputPath = args[index + 1]
            args.removeSubrange(index...index + 1)
        }
        let flags = try Flags(args, allowed: ["--json"])
        let data = try ProfileFiles.exportData(try store.loadProfile(), asJSON: flags.has("--json"))
        if let outputPath {
            try data.write(to: URL(fileURLWithPath: (outputPath as NSString).expandingTildeInPath))
            output("Wrote \(outputPath)")
        } else {
            output(String(decoding: data, as: UTF8.self))
        }
        return 0
    }

    private func login(_ args: [String]) throws -> Int32 {
        var settings = store.loadSettings()
        switch args.first {
        case "enable":
            try loginAgent.install(executablePath: executablePath)
            settings.enforceAtLogin = true
            try store.save(settings)
            output("Enabled. The configuration is re-applied at every login (log: \(LoginAgent.logURL.path)).")
        case "disable":
            try loginAgent.uninstall()
            settings.enforceAtLogin = false
            try store.save(settings)
            output("Disabled.")
        case "status", nil:
            output(settings.enforceAtLogin && loginAgent.isInstalled
                ? "Enabled (\(loginAgent.installedExecutable ?? "?"))"
                : "Disabled")
        default:
            throw UsageError(message: "login expects enable, disable or status")
        }
        return 0
    }
}

private struct Flags {
    let values: Set<String>

    init(_ args: [String], allowed: Set<String>) throws {
        for arg in args where !allowed.contains(arg) {
            throw CLI.UsageError(message: "unknown option '\(arg)'")
        }
        values = Set(args)
    }

    func has(_ flag: String) -> Bool { values.contains(flag) }
}
