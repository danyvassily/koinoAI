import SwiftUI

struct LocalChatView: View {
    @EnvironmentObject private var store: ModelStore
    @State private var selectedID = ""
    @State private var prompt = ""
    @State private var answer = ""
    @State private var error: String?
    @State private var generation: Task<Void, Never>?
    @State private var useGPU = true
    @State private var capabilities: InferenceCapabilities?
    @State private var engine = LocalInferenceEngine()

    var body: some View {
        NavigationStack {
            Form {
                Section("Modèle") {
                    Picker("Modèle local", selection: $selectedID) {
                        Text("Choisir un modèle").tag("")
                        ForEach(store.models) { model in Text(model.filename).tag(model.id) }
                    }.disabled(generation != nil)
                    Toggle("Accélération GPU", isOn: $useGPU).disabled(generation != nil)
                    if let capabilities {
                        let gpuLabel = capabilities.supportsGPU ? "oui" : "non"
                        Text("Contexte : \(capabilities.contextTokenLimit) tokens · sortie : \(capabilities.maxOutputTokenLimit) · GPU : \(gpuLabel)")
                            .font(.caption)
                    } else {
                        Text("Contexte : 2 048 tokens. Les capacités seront confirmées au chargement.")
                            .font(.caption)
                    }
                }
                Section("Message") {
                    TextField("Votre message", text: $prompt, axis: .vertical)
                        .lineLimit(3...8).disabled(generation != nil)
                    Button("Générer") { start() }
                        .disabled(generation != nil || selectedID.isEmpty || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if generation != nil {
                        ProgressView()
                        Button("Arrêter", role: .destructive) { stop() }
                    }
                }
                Section("Réponse locale") {
                    if let error { Text(error).foregroundStyle(.red) }
                    Text(answer.isEmpty ? "Aucune réponse" : answer).textSelection(.enabled)
                }
            }
            .navigationTitle("Chat local")
            .onDisappear { shutdown() }
        }
    }

    @MainActor private func start() {
        guard generation == nil, let model = store.models.first(where: { $0.id == selectedID }),
              let url = store.weightsURL(for: model) else { return }
        guard ProcessInfo.processInfo.thermalState != .critical else {
            error = "Appareil trop chaud pour démarrer."
            return
        }
        let input = prompt
        let gpu = useGPU
        answer = ""
        error = nil
        store.lockModel(model.id)
        generation = Task {
            defer { store.unlockModel(model.id); generation = nil }
            do {
                capabilities = try await engine.load(modelURL: url, useGPU: gpu)
                let request = try InferenceRequest(messages: [.init(role: .user, content: input)])
                let stream = try await engine.stream(request)
                for try await fragment in stream {
                    try Task.checkCancellation()
                    if ProcessInfo.processInfo.thermalState == .critical {
                        error = "Génération arrêtée : état thermique critique."
                        break
                    }
                    answer += fragment
                }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    @MainActor private func stop() {
        generation?.cancel()
        Task { await engine.cancel() }
    }

    @MainActor private func shutdown() {
        generation?.cancel()
        Task {
            await engine.cancel()
            await engine.unload()
        }
    }
}
