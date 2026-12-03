import Foundation
import SwiftUI
import CryptoKit

struct InstalledModel: Codable, Identifiable {
    let id: String
    let repository: String
    let revision: String
    let filename: String
    let bytes: Int64
}

enum ModelStorageError: LocalizedError {
    case invalidPath, invalidRevision, invalidFile, alreadyInstalled, busy
    var errorDescription: String? {
        switch self {
        case .invalidPath: return "Chemin de modèle invalide."
        case .invalidRevision: return "Révision Git invalide."
        case .invalidFile: return "Le fichier reçu n’est pas un GGUF valide."
        case .alreadyInstalled: return "Ce modèle est déjà installé."
        case .busy: return "Un téléchargement est déjà en cours."
        }
    }
}

enum ModelPaths {
    static func downloadURL(repository: String, revision: String, filename: String) throws -> URL {
        let repo = repository.split(separator: "/", omittingEmptySubsequences: false)
        let file = filename.split(separator: "/", omittingEmptySubsequences: false)
        func safe(_ part: Substring) -> Bool {
            !part.isEmpty && part != "." && part != ".." &&
            !part.contains("\\") && !part.contains("%") &&
            !part.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        }
        guard (1...2).contains(repo.count), repo.allSatisfy({ safe($0) && $0.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45,46,95].contains($0) } }),
              file.allSatisfy(safe), filename.lowercased().hasSuffix(".gguf") else { throw ModelStorageError.invalidPath }
        guard revision.utf8.count == 40, revision.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { throw ModelStorageError.invalidRevision }
        var url = URL(string: "https://huggingface.co")!
        for part in repo { url.appendPathComponent(String(part)) }
        url.appendPathComponent("resolve")
        url.appendPathComponent(revision)
        for part in file { url.appendPathComponent(String(part)) }
        return url
    }
    static func identifier(repository: String, revision: String, filename: String) -> String {
        SHA256.hash(data: Data([repository, revision, filename].joined(separator: "\n").utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
    static func validateGGUF(_ url: URL) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard try handle.read(upToCount: 4) == Data("GGUF".utf8) else { throw ModelStorageError.invalidFile }
    }
}

@MainActor
final class ModelStore: ObservableObject {
    @Published private(set) var models: [InstalledModel] = []
    @Published private(set) var activeFilename: String?
    @Published private(set) var progress: Double?
    @Published var error: String?
    @Published private(set) var lockedIDs: Set<String> = []
    func lockModel(_ id: String) { lockedIDs.insert(id) }
    func unlockModel(_ id: String) { lockedIDs.remove(id) }
    private var task: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?
    private let session: URLSession = .init(configuration: .default)
    private let root: URL

    init() {
        root = URL.applicationSupportDirectory.appendingPathComponent("KoinoModels", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var directory = root
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            reload()
        } catch { self.error = error.localizedDescription }
    }

    func weightsURL(for model: InstalledModel) -> URL? {
        guard models.contains(where: { $0.id == model.id }) else { return nil }
        return root.appendingPathComponent(model.id).appendingPathComponent("model.gguf")
    }

    private func reload() {
        do {
            let folders = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            models = folders.filter { !$0.lastPathComponent.hasPrefix(".partial-") }.compactMap { folder in
                guard let data = try? Data(contentsOf: folder.appendingPathComponent("metadata.json")),
                      let model = try? JSONDecoder().decode(InstalledModel.self, from: data),
                      model.id == folder.lastPathComponent,
                      FileManager.default.fileExists(atPath: folder.appendingPathComponent("model.gguf").path) else { return nil }
                return model
            }.sorted { $0.repository < $1.repository }
        } catch { self.error = error.localizedDescription }
    }

    func download(repository: String, revision: String, filename: String) {
        do {
            guard task == nil else { throw ModelStorageError.busy }
            let url = try ModelPaths.downloadURL(repository: repository, revision: revision, filename: filename)
            let id = ModelPaths.identifier(repository: repository, revision: revision, filename: filename)
            guard !models.contains(where: { $0.id == id }) else { throw ModelStorageError.alreadyInstalled }
            let staging = root.appendingPathComponent(".partial-" + UUID().uuidString, isDirectory: true)
            let destination = root.appendingPathComponent(id, isDirectory: true)
            error = nil
            activeFilename = filename
            progress = nil
            let download = session.downloadTask(with: url) { [weak self] temporary, response, failure in
                // URLSession temporary files must be moved before this callback returns.
                let result = Result {
                    if let failure { throw failure }
                    guard let http = response as? HTTPURLResponse else { throw HubError.invalidResponse }
                    guard (200..<300).contains(http.statusCode) else { throw HubError.http(http.statusCode) }
                    guard let temporary else { throw ModelStorageError.invalidFile }
                    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
                    do {
                        try ModelPaths.validateGGUF(temporary)
                        let weights = staging.appendingPathComponent("model.gguf")
                        try FileManager.default.moveItem(at: temporary, to: weights)
                        let size = try weights.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                        let metadata = InstalledModel(id: id, repository: repository, revision: revision, filename: filename, bytes: Int64(size))
                        try JSONEncoder().encode(metadata).write(to: staging.appendingPathComponent("metadata.json"), options: .atomic)
                        try FileManager.default.moveItem(at: staging, to: destination)
                    } catch {
                        try? FileManager.default.removeItem(at: staging)
                        throw error
                    }
                }
                Task { @MainActor in
                    guard let self else { return }
                    self.observation = nil
                    self.task = nil
                    self.activeFilename = nil
                    self.progress = nil
                    if case .failure(let failure) = result, (failure as NSError).code != NSURLErrorCancelled {
                        self.error = failure.localizedDescription
                    }
                    self.reload()
                }
            }
            task = download
            let taskID = download.taskIdentifier
            observation = download.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] value, _ in
                let fraction = value.totalUnitCount > 0 ? value.fractionCompleted : nil
                Task { @MainActor in
                    guard self?.task?.taskIdentifier == taskID else { return }
                    self?.progress = fraction
                }
            }
            download.resume()
        } catch { self.error = error.localizedDescription }
    }

    func cancel() { task?.cancel() }

    func remove(_ model: InstalledModel) {
        guard !lockedIDs.contains(model.id) else { error = "Modèle en cours d’utilisation."; return }
        guard models.contains(where: { $0.id == model.id }) else { return }
        do {
            try FileManager.default.removeItem(at: root.appendingPathComponent(model.id))
            reload()
        } catch { self.error = error.localizedDescription }
    }
}
