import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var store: ModelStore
    @State private var pendingRemoval: InstalledModel?

    var body: some View {
        NavigationStack {
            List {
                if let filename = store.activeFilename {
                    Section("Téléchargement en cours") {
                        Text(filename).font(.subheadline)
                        if let progress = store.progress {
                            ProgressView(value: min(1, max(0, progress)))
                            Text(progress.formatted(.percent.precision(.fractionLength(0))))
                                .font(.caption.monospacedDigit())
                        } else { ProgressView() }
                        Button("Annuler", role: .destructive) { store.cancel() }
                    }
                }
                if let error = store.error {
                    Section("Information") {
                        Text(error).foregroundStyle(.red)
                        Button("Effacer") { store.error = nil }
                    }
                }
                Section("Modèles locaux") {
                    if store.models.isEmpty {
                        ContentUnavailableView("Aucun modèle installé", systemImage: "square.stack",
                            description: Text("Choisissez un fichier GGUF dans Explorer."))
                    }
                    ForEach(store.models) { model in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(model.repository).font(.headline)
                            Text(model.filename).font(.subheadline)
                            Text(ByteCountFormatter.string(fromByteCount: model.bytes, countStyle: .file))
                                .font(.caption).foregroundStyle(.secondary)
                            Text("Moteur non connecté").font(.caption).foregroundStyle(.secondary)
                            Button("Supprimer", role: .destructive) { pendingRemoval = model }
                        }
                    }
                }
            }
            .navigationTitle("Bibliothèque")
            .confirmationDialog("Supprimer ce modèle ?", isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ), titleVisibility: .visible, presenting: pendingRemoval) { model in
                Button("Supprimer", role: .destructive) { store.remove(model); pendingRemoval = nil }
            } message: { model in Text(model.filename) }
        }
    }
}
