import SwiftUI

@main
struct KoinoAIApp: App {
    @StateObject private var store = ModelStore()
    var body: some Scene {
        WindowGroup {
            TabView {
                ExplorerView()
                    .tabItem { Label("Explorer", systemImage: "magnifyingglass") }
                LibraryView().tabItem { Label("Bibliothèque", systemImage: "square.stack") }
                LocalChatView().tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
                ServerView().tabItem { Label("Serveur", systemImage: "server.rack") }
                SettingsView().tabItem { Label("Réglages", systemImage: "gearshape") }
            }
            .environmentObject(store)
        }
    }
}
