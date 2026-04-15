import SwiftUI
import SwiftData

@main
struct YourAppNameApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        // StoredSource added — must be included so SwiftData creates its table
        .modelContainer(for: [StoredSession.self, StoredMessage.self, StoredSource.self])
    }
}
