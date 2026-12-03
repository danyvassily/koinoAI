import SwiftUI

struct MLXChatView: View {
    @EnvironmentObject private var inference: InferenceCoordinator
    @State private var modelID = "mlx-community/Qwen3-0.6B-4bit"
    @State private var prompt = ""
    @State private var answer = ""
    @State private var error: String?
    @State private var generation: Task<Void, Never>?
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Modèle MLX Swift") {
                    TextField("organisation/modèle", text: $modelID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isLoading || generation != nil)
                    Button(isLoading ? "Chargement…" : "Charger depuis Hugging Face") {
                        loadModel()
                    }
                    .disabled(isLoading || generation != nil || modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let loadedModelID = inference.mlxModelID {
                        Label(loadedModelID, systemImage: "checkmark.circle")
                            .font(.caption)
                            .foregroundStyle(.green)
                        Button("Décharger", role: .destructive) { unloadModel() }
                            .disabled(generation != nil)
                    }
                    Text("MLX utilise les modèles Hugging Face safetensors. Les fichiers GGUF de la bibliothèque locale restent sur le chemin SwiftLlama.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Message") {
                    TextField("Votre message", text: $prompt, axis: .vertical)
                        .lineLimit(3...8)
                        .disabled(generation != nil || inference.mlxModelID == nil)
                    Button(generation == nil ? "Générer" : "Arrêter") {
                        if generation == nil { generate() } else { stop() }
                    }
                    .disabled((generation == nil && inference.mlxModelID == nil) || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section("Réponse MLX") {
                    if let error { Text(error).foregroundStyle(.red) }
                    Text(answer.isEmpty ? "Aucune réponse" : answer).textSelection(.enabled)
                }
            }
            .navigationTitle("MLX Swift")
            .onDisappear { stop() }
        }
    }

    private func loadModel() {
        isLoading = true
        error = nil
        let requestedID = modelID
        Task {
            do {
                try await inference.loadMLX(modelID: requestedID)
            } catch {
                self.error = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func unloadModel() {
        inference.unloadMLX()
    }

    private func generate() {
        guard generation == nil else { return }
        let input = prompt
        answer = ""
        error = nil
        generation = Task {
            defer { generation = nil }
            do {
                let request = try InferenceRequest(messages: [.init(role: .user, content: input)])
                let stream = try await inference.streamMLX(request.messages)
                for try await fragment in stream {
                    try Task.checkCancellation()
                    answer += fragment
                }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func stop() {
        generation?.cancel()
        generation = nil
        inference.cancelMLX()
    }
}
