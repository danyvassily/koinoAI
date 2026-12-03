import SwiftUI

@main
struct KoinoAIApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                ExplorerView()
                    .tabItem { Label("Explorer", systemImage: "magnifyingglass") }
                NavigationStack {
                    ContentUnavailableView("Bibliothèque", systemImage: "square.stack",
                        description: Text("Le gestionnaire de modèles locaux reste à intégrer."))
                    .navigationTitle("Bibliothèque")
                }.tabItem { Label("Bibliothèque", systemImage: "square.stack") }
                NavigationStack {
                    ContentUnavailableView("Serveur indisponible", systemImage: "server.rack",
                        description: Text("Le moteur d’inférence et le pont Rust/iOS ne sont pas encore connectés."))
                    .navigationTitle("Serveur")
                }.tabItem { Label("Serveur", systemImage: "server.rack") }
            }
        }
    }
}
