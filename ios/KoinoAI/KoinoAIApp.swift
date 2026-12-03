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
                NavigationStack {
                    ContentUnavailableView("Serveur indisponible", systemImage: "server.rack",
                        description: Text("Le moteur d’inférence et le pont Rust/iOS ne sont pas encore connectés."))
                    .navigationTitle("Serveur")
                }.tabItem { Label("Serveur", systemImage: "server.rack") }
                SettingsView().tabItem { Label("Réglages", systemImage: "gearshape") }
            }
            .environmentObject(store)
        }
    }
}
