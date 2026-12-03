import SwiftUI

struct ExplorerView: View {
    @State private var query = ""
    @State private var ggufOnly = true
    @State private var models: [HubModel] = []
    @State private var loading = false
    @State private var error: String?
    private let hub = HubClient()

    var body: some View {
        NavigationStack {
            List {
                Toggle("Modèles GGUF uniquement", isOn: $ggufOnly)
                if loading { ProgressView("Recherche…") }
                if let error { Text(error).foregroundStyle(.red) }
                if !loading && error == nil && models.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
                ForEach(models) { model in
                    NavigationLink {
                        ModelDetailView(model: model)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(model.id).font(.headline)
                            Text(model.pipeline_tag ?? "Type non renseigné").font(.caption)
                            if model.isGGUFCandidate {
                                Text("GGUF · compatibilité à vérifier").font(.caption).foregroundStyle(.secondary)
                            }
                            if let downloads = model.downloads {
                                Label(downloads.formatted(), systemImage: "arrow.down.circle")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Hugging Face")
            .searchable(text: $query, prompt: "Qwen, Gemma, LFM…")
            .task(id: SearchKey(query: query, gguf: ggufOnly)) { await search() }
        }
    }

    private struct SearchKey: Equatable { let query: String; let gguf: Bool }

    @MainActor private func search() async {
        loading = true
        error = nil
        models = []
        do {
            try await Task.sleep(for: .milliseconds(350))
            let result = try await hub.search(query, ggufOnly: ggufOnly)
            try Task.checkCancellation()
            models = result
            loading = false
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
            loading = false
        }
    }
}

struct ModelDetailView: View {
    let model: HubModel
    @EnvironmentObject private var store: ModelStore
    @State private var detail: HubDetail?
    @State private var error: String?
    var body: some View {
        List {
            Section("Modèle") {
                Text(model.id)
                if let sha = detail?.sha { Text(sha).font(.caption.monospaced()) }
                Text("La compatibilité du moteur reste à vérifier.")
                    .foregroundStyle(.secondary)
                if detail?.gated?.isGated == true {
                    Label("Modèle gated : licence à accepter sur Hugging Face avant téléchargement.", systemImage: "lock")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            if let error = store.error { Text(error).foregroundStyle(.red) }
            if let filename = store.activeFilename {
                Section("Téléchargement") {
                    Text(filename)
                    if let progress = store.progress { ProgressView(value: min(1, max(0, progress))) }
                    else { ProgressView() }
                    Button("Annuler", role: .destructive) { store.cancel() }
                }
            }
            Section("Fichiers") {
                if let error { Text(error).foregroundStyle(.red) }
                else if let detail {
                    ForEach(detail.siblings ?? []) { file in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(file.rfilename, systemImage: file.isGGUF ? "cpu" : "doc")
                            if file.isGGUF, let sha = detail.sha {
                                let id = ModelPaths.identifier(repository: model.id, revision: sha, filename: file.rfilename)
                                if store.models.contains(where: { $0.id == id }) {
                                    Label("Installé", systemImage: "checkmark.circle").foregroundStyle(.green)
                                } else {
                                    if detail.gated?.isGated == true {
                                        Text("Téléchargement bloqué jusqu’à l’acceptation de la licence.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Button("Télécharger") {
                                            store.download(repository: model.id, revision: sha, filename: file.rfilename,
                                                           expectedBytes: file.expectedBytes, expectedSHA256: file.expectedSHA256)
                                        }.disabled(store.activeFilename != nil)
                                    }
                                }
                            }
                        }
                    }
                } else { ProgressView() }
            }
        }
        .navigationTitle("Détails")
        .task(id: model.id) {
            do { detail = try await HubClient().detail(model.id) }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
