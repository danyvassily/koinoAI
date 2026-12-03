import SwiftUI

struct ServerView: View {
    @AppStorage("koino.server.baseURL") private var baseURL = "http://127.0.0.1:8080"
    @State private var token = ""
    @State private var hasToken = false
    @State private var health: ServerHealth?
    @State private var models: [ServerModel] = []
    @State private var error: String?
    @State private var isLoading = false
    private let client = ServerClient()

    var body: some View {
        NavigationStack {
            Form {
                Section("Connexion Rust") {
                    TextField("http://hôte:8080", text: $baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    SecureField("Token API", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Button("Enregistrer le token") { saveToken() }
                            .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if hasToken {
                            Button("Supprimer", role: .destructive) { deleteToken() }
                        }
                    }
                    Button(isLoading ? "Vérification…" : "Vérifier la connexion") { refresh() }
                        .disabled(isLoading)
                }
                if let health {
                    Section("État") {
                        Label(health.status.capitalized, systemImage: health.inferenceReady ? "checkmark.circle" : "exclamationmark.triangle")
                            .foregroundStyle(health.inferenceReady ? .green : .orange)
                        Text(health.inferenceReady ? "Inference disponible" : "Serveur joignable, moteur non chargé")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Modèles exposés") {
                    if models.isEmpty {
                        Text("Aucun modèle exposé par le serveur.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(models) { model in
                            VStack(alignment: .leading) {
                                Text(model.id)
                                if let ownedBy = model.ownedBy { Text(ownedBy).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
                Section("Sécurité") {
                    Text("Le token est conservé dans le Keychain. Utilisez HTTPS ou un réseau privé de confiance pour une adresse distante.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Serveur")
            .task {
                hasToken = (try? ServerTokenStore().read()) != nil
                refresh()
            }
        }
    }

    private func saveToken() {
        do {
            try ServerTokenStore().save(token)
            token = ""
            hasToken = true
            error = nil
        } catch let failure { error = failure.localizedDescription }
    }

    private func deleteToken() {
        do {
            try ServerTokenStore().delete()
            hasToken = false
            models = []
            error = nil
        } catch let failure { error = failure.localizedDescription }
    }

    private func refresh() {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        let configuredURL = baseURL
        Task {
            do {
                let currentHealth = try await client.health(baseURL: configuredURL)
                let serverModels: [ServerModel]
                if let savedToken = try ServerTokenStore().read() {
                    serverModels = try await client.models(baseURL: configuredURL, token: savedToken)
                } else {
                    serverModels = []
                }
                await MainActor.run {
                    health = currentHealth
                    models = serverModels
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    health = nil
                    models = []
                    self.error = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
}
