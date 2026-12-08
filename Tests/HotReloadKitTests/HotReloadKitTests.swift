import Combine
import SwiftUI
import XCTest
@testable import HotReloadKit

final class HotReloadKitTests: XCTestCase {
    func testVersionMatchesRelease() {
        XCTAssertEqual(HotReload.version, "1.0.0")
    }

    @MainActor
    func testFailureSummaryExtractsFirstCompilerError() {
        XCTAssertEqual(HotReloadRoot<EmptyView>.failureSummary(nil), "Reload failed")
        XCTAssertEqual(HotReloadRoot<EmptyView>.failureSummary(""), "Reload failed")

        let diagnostic = """
        note: while compiling view body
        /Users/dev/App/Sources/ContentView.swift:42:13: error: cannot find 'missingValue' in scope
        /Users/dev/App/Sources/ContentView.swift:45:9: error: second error
        """
        XCTAssertEqual(
            HotReloadRoot<EmptyView>.failureSummary(diagnostic),
            "ContentView.swift:42:13: error: cannot find 'missingValue' in scope"
        )

        XCTAssertEqual(
            HotReloadRoot<EmptyView>.failureSummary("Unexpected build failure\nSecond line"),
            "Unexpected build failure"
        )
    }

    @MainActor
    func testViewModifierAndRootInitializers() {
        _ = Text("Hello").hotreload()
        _ = Text("Hello").hotreload(showsStatus: true)
        _ = HotReloadRoot { Text("Hello") }
        _ = HotReloadRoot(showsStatus: false) { Text("Hello") }
    }

    @MainActor
    func testOnReloadNotificationHandling() {
        var calls = 0
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
        let expectation = expectation(description: "Receives reloaded notification")
        let cancellable = HotReload.onReload {
            calls += 1
            expectation.fulfill()
        }
        NotificationCenter.default.post(
            name: HotReload.event,
            object: nil,
            userInfo: ["stage": "compiling"]
        )
        NotificationCenter.default.post(
            name: HotReload.event,
            object: nil,
            userInfo: ["stage": "reloaded"]
        )
        wait(for: [expectation], timeout: 2.0)
        XCTAssertEqual(calls, 1)

        cancellable.cancel()
        NotificationCenter.default.post(
            name: HotReload.event,
            object: nil,
            userInfo: ["stage": "reloaded"]
        )
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(calls, 1)
        #else
        let cancellable = HotReload.onReload {
            calls += 1
        }
        NotificationCenter.default.post(
            name: HotReload.event,
            object: nil,
            userInfo: ["stage": "reloaded"]
        )
        cancellable.cancel()
        XCTAssertEqual(calls, 0)
        #endif
    }

    #if DEBUG && os(iOS) && targetEnvironment(simulator)
    @MainActor
    func testXcodeReloadSkipsPreviewsTestsAndCliLaunches() {
        XCTAssertTrue(XcodeReload.shouldStart(environment: [:]))
        XCTAssertFalse(XcodeReload.shouldStart(environment: ["SWIFT_HOT_RELOAD_LOG": "/tmp/events.jsonl"]))
        XCTAssertFalse(XcodeReload.shouldStart(environment: ["XCODE_RUNNING_FOR_PREVIEWS": "1"]))
        XCTAssertFalse(XcodeReload.shouldStart(environment: ["XCTestConfigurationFilePath": "/tmp/test.xctestconfiguration"]))
        XCTAssertFalse(XcodeReload.shouldStart(environment: ["XCTestBundlePath": "/tmp/AppTests.xctest"]))
    }

    @MainActor
    func testXcodeReloadPrunesOldDeadSessions() throws {
        let state = FileManager.default.temporaryDirectory
            .appendingPathComponent("hotreloadkit-prune-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: state) }

        func makeSession(_ name: String, pid: Int32?, ageSeconds: TimeInterval) throws -> URL {
            let dir = state.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let pid {
                let data = try JSONSerialization.data(withJSONObject: ["pid": pid])
                try data.write(to: dir.appendingPathComponent("session.json"))
            }
            let modified = Date().addingTimeInterval(-ageSeconds)
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: dir.path)
            return dir
        }

        let current = try makeSession("session-current", pid: nil, ageSeconds: 500)
        let oldLive = try makeSession("session-live", pid: getpid(), ageSeconds: 400)
        let oldDead = try makeSession("session-dead-old", pid: 999_999, ageSeconds: 300)
        let recentOne = try makeSession("session-recent-1", pid: 999_999, ageSeconds: 20)
        let recentTwo = try makeSession("session-recent-2", pid: 999_999, ageSeconds: 10)

        XcodeReload.pruneSessions(in: state, keeping: 2, preserving: current.lastPathComponent)

        XCTAssertTrue(FileManager.default.fileExists(atPath: current.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: oldLive.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recentOne.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recentTwo.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldDead.path))
    }
    #endif
}
