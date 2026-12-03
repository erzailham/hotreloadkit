import SwiftUI

public extension View {
    /// Refreshes this view after a successful reload in a Debug iOS Simulator build.
    @MainActor
    func hotreload() -> some View {
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
        HotReloadRoot(showsStatus: false) { self }
        #else
        self
        #endif
    }
}

/// Refreshes its content after a hot reload in a Debug iOS Simulator build.
/// A successful reload can reset state stored inside the content.
@MainActor
public struct HotReloadRoot<Content: View>: View {
    #if DEBUG && os(iOS) && targetEnvironment(simulator)
    @State private var revision = 0
    @State private var status: String?
    #endif

    private let content: () -> Content
    private let showsStatus: Bool

    public init(@ViewBuilder content: @escaping () -> Content) {
        self.init(showsStatus: true, content: content)
    }

    fileprivate init(showsStatus: Bool, @ViewBuilder content: @escaping () -> Content) {
        self.showsStatus = showsStatus
        self.content = content
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
        XcodeReload.start()
        #endif
    }

    public var body: some View {
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
        content()
            .id(revision)
            .overlay(alignment: .top) {
                if showsStatus, let status {
                    Text(verbatim: status)
                        .font(.caption.monospaced())
                        .lineLimit(2)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.9), in: Capsule())
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .allowsHitTesting(false)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: HotReload.event)) { event in
                let stage = event.userInfo?["stage"] as? String
                switch stage {
                case "reloaded":
                    revision += 1
                    if showsStatus, let milliseconds = event.userInfo?["duration_ms"] as? Int {
                        status = "Reloaded · \(milliseconds) ms"
                    }
                case "failed" where showsStatus:
                    status = Self.failureSummary(event.userInfo?["diagnostics"] as? String)
                default:
                    break
                }
            }
        #else
        content()
        #endif
    }

    #if DEBUG && os(iOS) && targetEnvironment(simulator)
    private static func failureSummary(_ diagnostic: String?) -> String {
        let lines = diagnostic?.split(separator: "\n") ?? []
        guard let first = lines.first(where: { $0.contains("error:") }) ?? lines.first else {
            return "Reload failed"
        }
        guard let separator = first.range(of: ": error:") else { return String(first) }
        let location = first[..<separator.lowerBound]
        let filename = location.split(separator: "/").last ?? location
        return String(filename) + first[separator.lowerBound...]
    }
    #endif
}
