#if DEBUG && targetEnvironment(simulator)
import Darwin
import Foundation

final class HotReloadSession {
    static let current = HotReloadSession()

    let activityLog: String
    private let worktree: String
    private let sourceRoots: [String]
    private let warmup: String?
    private let logPath: String
    private let log: FileHandle
    private(set) var isReady = false
    private var didReload = false
    private var compilerErrors: String?
    private var attempt: Attempt?

    private struct Attempt {
        let source: String
        let sourceMtime: Int64
        let started: ContinuousClock.Instant
    }

    private init?() {
        let env = ProcessInfo.processInfo.environment
        guard let root = env["SWIFT_HOT_RELOAD_ROOT"],
              let roots = env["SWIFT_HOT_RELOAD_SOURCES"]?.data(using: .utf8),
              let sources = try? JSONDecoder().decode([String].self, from: roots),
              let activityLog = env["SWIFT_HOT_RELOAD_ACTIVITY_LOG"],
              let logPath = env["SWIFT_HOT_RELOAD_LOG"],
              let log = FileHandle(forWritingAtPath: logPath) else { return nil }
        self.worktree = root
        self.sourceRoots = sources
        self.warmup = env["SWIFT_HOT_RELOAD_WARMUP"]
        self.logPath = logPath
        self.activityLog = activityLog
        self.log = log
    }

    func watch(engine: InjectionBase) {
        Reloader.tmpbase = URL(fileURLWithPath: logPath).deletingLastPathComponent().path + "/InjectionLite"
        Recompiler.onCompilationEvent = { [weak self] _, stage, detail in
            guard let self else { return }
            if stage == "failed" {
                self.compilerErrors = detail
            } else {
                self.emit(stage, attempt: self.attempt)
            }
        }
        engine.watcher = FileWatcher(roots: watchedRoots(), callback: { [weak self, weak engine] files in
            guard let self, let engine else { return }
            for file in files.sorted() {
                self.reload(file, engine: engine)
            }
        })
        emit("watching")
        if warmup == nil {
            isReady = true
            emit("ready")
        }
    }

    private func watchedRoots() -> [String] {
        var candidates = sourceRoots
        if let warmup {
            candidates.append(URL(fileURLWithPath: warmup).deletingLastPathComponent().path)
        }
        var collapsed: [String] = []
        for path in Set(candidates).sorted() {
            if collapsed.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
                continue
            }
            collapsed.append(path)
        }
        return collapsed.isEmpty ? [worktree] : collapsed
    }

    func receiveWarmup(_ changes: NSArray) {
        guard let warmup, changes.contains(warmup) else { return }
        isReady = true
        emit("ready")
    }

    func complete() {
        didReload = true
    }

    private func reload(_ file: String, engine: InjectionBase) {
        let buildSource = URL(fileURLWithPath: file).resolvingSymlinksInPath().path
        guard let canonicalPath = realpath(buildSource, nil) else { return }
        defer { free(canonicalPath) }
        // Foundation uses /var in build paths, while the launcher records /private/var.
        let source = String(cString: canonicalPath)
        guard source.hasSuffix(".swift"), source.hasPrefix(worktree + "/"),
              sourceRoots.contains(where: { source.hasPrefix($0 + "/") }) else { return }
        var metadata = stat()
        guard stat(source, &metadata) == 0 else { return }
        let mtime = Int64(metadata.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(metadata.st_mtimespec.tv_nsec)
        let attempt = Attempt(source: source, sourceMtime: mtime, started: .now)
        self.attempt = attempt
        didReload = false
        compilerErrors = nil
        engine.inject(source: buildSource)
        if didReload {
            emit("reloaded", attempt: attempt)
        } else {
            emit("failed", attempt: attempt, diagnostics: compilerErrors ??
                 "\(source):1: error: InjectionLite could not compile or load this file. Inspect the simulator log or rebuild.")
        }
        self.attempt = nil
    }

    private func emit(_ stage: String, attempt: Attempt? = nil, diagnostics: String? = nil) {
        let occurred = ContinuousClock.now
        let timestamp = Date().timeIntervalSince1970
        // The engine enqueues its object sweep before the terminal event.
        DispatchQueue.main.async {
            let reloaded = stage == "reloaded"
            var event: [String: Any] = [
                "stage": stage,
                "timestamp": reloaded ? Date().timeIntervalSince1970 : timestamp
            ]
            if stage == "ready" {
                NSLog("HotReloadKit is ready. Save a Swift edit to reload.")
                event["pid"] = ProcessInfo.processInfo.processIdentifier
            }
            if let attempt {
                let duration = attempt.started.duration(to: reloaded ? .now : occurred).components
                event["source"] = attempt.source
                event["source_mtime_ns"] = attempt.sourceMtime
                event["duration_ms"] = Int(duration.seconds * 1_000 + duration.attoseconds / 1_000_000_000_000_000)
            }
            event["diagnostics"] = diagnostics
            NotificationCenter.default.post(name: .init("SwiftHotReloadEvent"), object: nil, userInfo: event)
            do {
                var line = try JSONSerialization.data(withJSONObject: event, options: [.sortedKeys])
                line.append(0x0A)
                try self.log.write(contentsOf: line)
            } catch {
                NSLog("Swift hot reload could not write its event log: %@", error.localizedDescription)
            }
        }
    }
}
#endif
