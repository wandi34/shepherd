import Foundation

/// Calls `onChange` when the user's LaunchServices preferences change (another app grabbed a default),
/// plus a periodic fallback poll. Callbacks are delivered on the main queue, debounced.
public final class ChangeWatcher: @unchecked Sendable {
    public static var launchServicesDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.LaunchServices", isDirectory: true)
    }

    private let directory: URL
    private let interval: TimeInterval
    private let onChange: @MainActor @Sendable () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var timer: DispatchSourceTimer?
    private var pending: DispatchWorkItem?

    public init(
        directory: URL = ChangeWatcher.launchServicesDirectory,
        interval: TimeInterval = 60,
        onChange: @escaping @MainActor @Sendable () -> Void
    ) {
        self.directory = directory
        self.interval = interval
        self.onChange = onChange
    }

    public func start() {
        stop()
        let fd = open(directory.path, O_EVTONLY)
        if fd >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
            source.setEventHandler { [weak self] in self?.fire() }
            source.setCancelHandler { close(fd) }
            source.resume()
            self.source = source
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in self?.fire() }
        timer.resume()
        self.timer = timer
    }

    public func stop() {
        source?.cancel()
        source = nil
        timer?.cancel()
        timer = nil
        pending?.cancel()
        pending = nil
    }

    private func fire() {
        pending?.cancel()
        let onChange = onChange
        let item = DispatchWorkItem { MainActor.assumeIsolated { onChange() } }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    deinit { stop() }
}
