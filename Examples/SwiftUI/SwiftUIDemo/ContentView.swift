import HotReloadKit
import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationView {
            List {
                NavigationLink("Deep work") {
                    SessionDetail()
                }
                .accessibilityIdentifier("deep-work")
            }
            .navigationTitle("Focus sessions")
        }
        .navigationViewStyle(.stack)
    }
}

private struct SessionDetail: View {
    @State private var showNotes = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SessionCard().hotreload()

                Toggle("Show notes", isOn: $showNotes)
                    .accessibilityIdentifier("show-notes")
                if showNotes {
                    Text("Silence notifications before starting.")
                }
            }
            .padding(24)
        }
        .navigationTitle("Deep work")
    }
}

struct SessionCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Focus block")
                .font(.headline)
            Text("25 minutes")
                .font(.largeTitle.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(Color.blue.opacity(0.15), in: RoundedRectangle(cornerRadius: 20))
    }
}
