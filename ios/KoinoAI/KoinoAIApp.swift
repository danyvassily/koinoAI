import SwiftUI

@main
struct KoinoAIApp: App {
    @StateObject private var store = ModelStore()
    @StateObject private var inference = InferenceCoordinator()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView {
                ExplorerView()
                    .tabItem { Label("Explorer", systemImage: "magnifyingglass") }
                LibraryView().tabItem { Label("Bibliothèque", systemImage: "square.stack") }
                LocalChatView().tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
                MLXChatView().tabItem { Label("MLX", systemImage: "sparkles") }
                ServerView().tabItem { Label("Serveur", systemImage: "server.rack") }
                SettingsView().tabItem { Label("Réglages", systemImage: "gearshape") }
            }
            .environmentObject(store)
            .environmentObject(inference)
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    inference.shutdown()
                }
            }
        }
    }
}
