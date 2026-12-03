import SwiftUI
import SwiftLlama

struct LocalChatView: View {
    @EnvironmentObject private var store: ModelStore
    @State private var selectedID = ""
    @State private var prompt = ""
    @State private var answer = ""
    @State private var error: String?
    @State private var generation: Task<Void, Never>?
    @State private var useGPU = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Modèle") {
                    Picker("Modèle local", selection: $selectedID) {
                        Text("Choisir un modèle").tag("")
                        ForEach(store.models) { model in Text(model.filename).tag(model.id) }
                    }.disabled(generation != nil)
                    Toggle("Accélération GPU", isOn: $useGPU).disabled(generation != nil)
                    Text("Contexte initial : 2 048 tokens. Compatibilité à vérifier sur appareil.").font(.caption)
                }
                Section("Message") {
                    TextField("Votre message", text: $prompt, axis: .vertical)
                        .lineLimit(3...8).disabled(generation != nil)
                    Button("Générer") { start() }
                        .disabled(generation != nil || selectedID.isEmpty || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if generation != nil {
                        ProgressView()
                        Button("Arrêter", role: .destructive) { generation?.cancel() }
                    }
                }
                Section("Réponse locale") {
                    if let error { Text(error).foregroundStyle(.red) }
                    Text(answer.isEmpty ? "Aucune réponse" : answer).textSelection(.enabled)
                }
            }
            .navigationTitle("Chat local")
            .onDisappear { generation?.cancel() }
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
                let service = LlamaService(modelUrl: url, config: .init(batchSize: 128, maxTokenCount: 2048, useGPU: gpu))
                let messages = [LlamaChatMessage(role: .user, content: input)]
                let stream = try await service.streamCompletion(of: messages, samplingConfig: .init(temperature: 0.7, seed: 42))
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
}
