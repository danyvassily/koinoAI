import SwiftUI

struct SettingsView: View {
    @State private var token = ""
    @State private var hasToken = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Hugging Face") {
                    SecureField("Token de lecture facultatif", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Enregistrer dans le trousseau") { save() }
                        .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if hasToken {
                        Label("Token enregistré dans le Keychain", systemImage: "checkmark.shield")
                            .foregroundStyle(.green)
                        Button("Supprimer le token", role: .destructive) { remove() }
                    }
                }
                Section("Confidentialité") {
                    Text("Le token est envoyé uniquement à Hugging Face pour les téléchargements authentifiés. Il n’est jamais affiché ni inclus dans les métadonnées du modèle.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            .navigationTitle("Réglages")
            .task { refresh() }
        }
    }

    private func refresh() {
        do { hasToken = try HFTokenStore().read() != nil }
        catch { message = error.localizedDescription }
    }

    private func save() {
        do {
            try HFTokenStore().save(token)
            token = ""
            hasToken = true
            message = "Token enregistré."
        } catch { message = error.localizedDescription }
    }

    private func remove() {
        do {
            try HFTokenStore().delete()
            hasToken = false
            message = "Token supprimé."
        } catch { message = error.localizedDescription }
    }
}
