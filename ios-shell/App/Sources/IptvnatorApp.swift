import SwiftUI

@main
struct IptvnatorApp: App {
    @StateObject private var shell = ShellState()

    var body: some Scene {
        WindowGroup {
            Group {
                if let url = shell.serverURL {
                    ShellWebView(url: url)
                } else {
                    Text("Starting IPTVnator…")
                }
            }
            .task { shell.start() }
        }
    }
}

@MainActor
final class ShellState: ObservableObject {
    @Published private(set) var serverURL: URL?

    private let server = LocalWebServer()

    func start() {
        guard serverURL == nil else { return }
        serverURL = server.start()
    }
}
