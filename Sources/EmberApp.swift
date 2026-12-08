import SwiftUI

@main
struct EmberApp: App {
    @StateObject private var store = ConversationStore()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(settings)
                .tint(Color("AccentColor"))
        }
    }
}
