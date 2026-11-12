import AppKit
import ShepherdCore

/// One binary, two modes: a known command (`status`, `apply`, …) runs the CLI, anything else starts the GUI.
@main
enum Entry {
    @MainActor
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if CLI.handles(arguments) {
            Task {
                let code = await CLI().run(arguments)
                exit(code)
            }
            dispatchMain()
        } else {
            ShepherdApp.main()
        }
    }
}
