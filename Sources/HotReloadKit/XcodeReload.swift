#if DEBUG && os(iOS) && targetEnvironment(simulator)
import Darwin
import Foundation

@MainActor
enum XcodeReload {
    private static let started: Void = {
        guard shouldStart() else { return }
        guard #available(iOS 16, *) else {
            NSLog("HotReloadKit requires an iOS 16 or newer Simulator for hot reload.")
            return
        }
        guard let url = Bundle.main.url(forResource: "HotReloadKit", withExtension: "json") else {
            NSLog("HotReloadKit setup is missing. Follow the Installation steps at https://github.com/erzailham/hotreloadkit#installation, then run the app again.")
            return
        }

        do {
            let config = try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: url))
            if let supportVersion = config.supportVersion, supportVersion != HotReload.version {
                NSLog(
                    "HotReloadKit support files are version %@, while the Swift package is %@. Run xcode-install again to refresh them.",
                    supportVersion,
                    HotReload.version
                )
            }
            try startSession(config)
        } catch {
            NSLog("HotReloadKit could not start: %@", error.localizedDescription)
        }
    }()

    private struct Configuration: Decodable {
        let engine: String
        let root: String
        let state: String
        let sourceRoots: [String]
        let buildLogs: String
        let supportVersion: String?
    }

    private struct Session: Codable {
        let bundle_id: String
        let simulator_udid: String
        let pid: Int32
        let source_roots: [String]
        let executable: String
        let started_at: TimeInterval
    }

    private struct SessionProcess: Decodable {
        let pid: Int32?
    }

    private struct EngineLoadError: LocalizedError {
        let detail: String

        var errorDescription: String? { "Could not load the reload engine. \(detail)" }
    }

    static func shouldStart(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard environment["SWIFT_HOT_RELOAD_LOG"] == nil else { return false }
        guard environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return false }
        guard environment["XCTestConfigurationFilePath"] == nil,
              environment["XCTestBundlePath"] == nil else { return false }
        return true
    }

    static func start() {
        _ = started
    }

    static func pruneSessions(in state: URL, keeping maxCount: Int = 10, preserving current: String? = nil) {
        let fileManager = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        guard let entries = try? fileManager.contentsOfDirectory(
            at: state,
            includingPropertiesForKeys: Array(keys),
            options: .skipsHiddenFiles
        ) else { return }

        let sessions = entries.compactMap { url -> (url: URL, modified: Date)? in
            guard url.lastPathComponent.hasPrefix("session-"),
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isDirectory == true,
                  values.isSymbolicLink != true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast)
        }.sorted { $0.modified > $1.modified }

        var kept = 0
        for entry in sessions {
            let name = entry.url.lastPathComponent
            if name == current {
                kept += 1
                continue
            }
            if kept < maxCount {
                kept += 1
                continue
            }
            if isSessionProcessAlive(in: entry.url) {
                continue
            }
            try? fileManager.removeItem(at: entry.url)
        }
    }

    private static func isSessionProcessAlive(in session: URL) -> Bool {
        let metadataURL = session.appendingPathComponent("session.json")
        guard let data = try? Data(contentsOf: metadataURL),
              let metadata = try? JSONDecoder().decode(SessionProcess.self, from: data),
              let pid = metadata.pid,
              pid > 0 else { return false }
        if kill(pid, 0) == 0 {
            return true
        }
        return errno == EPERM
    }

    private static func startSession(_ config: Configuration) throws {
        let state = URL(fileURLWithPath: config.state, isDirectory: true)
        let session = state.appendingPathComponent("session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let log = session.appendingPathComponent("events.jsonl")
        try Data().write(to: log)

        let metadata = Session(
            bundle_id: Bundle.main.bundleIdentifier ?? "",
            simulator_udid: ProcessInfo.processInfo.environment["SIMULATOR_UDID"] ?? "",
            pid: getpid(),
            source_roots: config.sourceRoots,
            executable: Bundle.main.executableURL?.path ?? "",
            started_at: Date().timeIntervalSince1970
        )
        try JSONEncoder().encode(metadata)
            .write(to: session.appendingPathComponent("session.json"), options: .atomic)

        let sources = String(decoding: try JSONEncoder().encode(config.sourceRoots), as: UTF8.self)
        setenv("SWIFT_HOT_RELOAD_ROOT", config.root, 1)
        setenv("SWIFT_HOT_RELOAD_SOURCES", sources, 1)
        setenv("SWIFT_HOT_RELOAD_ACTIVITY_LOG", config.buildLogs + "/Xcode.xcactivitylog", 1)
        setenv("SWIFT_HOT_RELOAD_LOG", log.path, 1)

        guard dlopen(config.engine, RTLD_NOW | RTLD_GLOBAL) != nil else {
            let detail = dlerror().map { String(cString: $0) } ?? config.engine
            throw EngineLoadError(detail: detail)
        }

        try Data((session.lastPathComponent + "\n").utf8)
            .write(to: state.appendingPathComponent("current"), options: .atomic)
        pruneSessions(in: state, preserving: session.lastPathComponent)
    }
}
#endif
