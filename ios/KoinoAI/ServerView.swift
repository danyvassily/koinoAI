import SwiftUI

struct ServerView: View {
    @AppStorage("koino.server.baseURL") private var baseURL = "http://127.0.0.1:8080"
    @State private var token = ""
    @State private var hasToken = false
    @State private var health: ServerHealth?
    @State private var models: [ServerModel] = []
    @State private var error: String?
    @State private var isLoading = false
    @State private var prompt = ""
    @State private var answer = ""
    @State private var chatTask: Task<Void, Never>?
    private let client = ServerClient()

    var body: some View {
        NavigationStack {
            Form {
                Section("Connexion Rust") {
                    TextField("http://hôte:8080", text: $baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    if let endpointKind = try? ServerClient.endpointKind(baseURL: baseURL) {
                        Label(endpointKind.label, systemImage: endpointKind.symbol)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
                if let model = models.first, health?.inferenceReady == true {
                    Section("Chat distant · \(model.id)") {
                        TextField("Votre message", text: $prompt, axis: .vertical)
                            .lineLimit(3...8)
                            .disabled(chatTask != nil)
                        Button(chatTask == nil ? "Envoyer en streaming" : "Arrêter") {
                            if chatTask == nil { send(model: model.id) } else { chatTask?.cancel() }
                        }
                        .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && chatTask == nil)
                        if !answer.isEmpty { Text(answer).textSelection(.enabled) }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
                Section("Sécurité") {
                    Text("Le token est conservé dans le Keychain. Pour Tailscale, utilisez MagicDNS (*.ts.net) ou une adresse tailnet 100.64.0.0/10 / fd7a:115c:a1e0::/48. L’application utilise le VPN Tailscale déjà installé et n’embarque aucune auth key.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Serveur")
            .task {
                hasToken = (try? ServerTokenStore().read()) != nil
                refresh()
            }
            .onDisappear { chatTask?.cancel() }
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

    private func send(model: String) {
        guard let savedToken = try? ServerTokenStore().read(), !savedToken.isEmpty else {
            error = ServerClientError.missingToken.localizedDescription
            return
        }
        let configuredURL = baseURL
        let input = prompt
        answer = ""
        error = nil
        chatTask = Task {
            do {
                let stream = try client.streamCompletion(
                    baseURL: configuredURL,
                    token: savedToken,
                    model: model,
                    messages: [ServerChatMessage(role: "user", content: input)]
                )
                for try await fragment in stream {
                    try Task.checkCancellation()
                    answer += fragment
                }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            chatTask = nil
        }
    }
}
