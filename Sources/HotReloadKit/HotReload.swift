import Combine
import Foundation

public enum HotReload {
    static let version = "1.0.0"
    static let event = Notification.Name("SwiftHotReloadEvent")

    /// Calls the handler on the main actor after a successful reload in a Debug iOS Simulator build.
    /// Retain the returned subscription for as long as the handler should run.
    @MainActor
    public static func onReload(_ perform: @escaping @MainActor () -> Void) -> AnyCancellable {
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
        XcodeReload.start()
        return NotificationCenter.default.publisher(for: event)
            .filter { $0.userInfo?["stage"] as? String == "reloaded" }
            .receive(on: DispatchQueue.main)
            .sink { _ in
                MainActor.assumeIsolated { perform() }
            }
        #else
        AnyCancellable {}
        #endif
    }
}
