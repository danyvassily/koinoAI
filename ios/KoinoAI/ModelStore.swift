import Foundation
import SwiftUI
import CryptoKit
import Security

struct InstalledModel: Codable, Identifiable {
    let id: String
    let repository: String
    let revision: String
    let filename: String
    let bytes: Int64
}

enum ModelStorageError: LocalizedError {
    case invalidPath, invalidRevision, invalidFile, sizeMismatch, checksumMismatch, alreadyInstalled, busy
    var errorDescription: String? {
        switch self {
        case .invalidPath: return "Chemin de modèle invalide."
        case .invalidRevision: return "Révision Git invalide."
        case .invalidFile: return "Le fichier reçu n’est pas un GGUF valide."
        case .sizeMismatch: return "La taille du fichier reçu ne correspond pas au catalogue."
        case .checksumMismatch: return "Le checksum SHA-256 du fichier reçu est invalide."
        case .alreadyInstalled: return "Ce modèle est déjà installé."
        case .busy: return "Un téléchargement est déjà en cours."
        }
    }
}

struct HFTokenStore: Sendable {
    private static let service = "studio.koino.ai.huggingface"
    private static let account = "read-token"

    static func validate(_ token: String) -> String? {
        let normalized = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty || normalized.count > 4096 ? nil : normalized
    }

    func read() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.status(status) }
        guard let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
            throw KeychainError.invalidData
        }
        return token
    }

    func save(_ token: String) throws {
        guard let normalized = Self.validate(token), let data = normalized.data(using: .utf8) else {
            throw KeychainError.invalidToken
        }
        let status = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = baseQuery
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.status(addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.status(status)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.status(status)
        }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account
        ]
    }

    enum KeychainError: LocalizedError {
        case invalidToken, invalidData, status(OSStatus)
        var errorDescription: String? {
            switch self {
            case .invalidToken: "Le token Hugging Face est vide ou trop long."
            case .invalidData: "Le token Hugging Face enregistré est illisible."
            case .status(let status): "Keychain : erreur \(status)."
            }
        }
    }
}

private final class HFDownloadDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        var redirected = request
        if !Self.isApprovedHost(request.url?.host) {
            redirected.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(redirected)
    }

    private static func isApprovedHost(_ host: String?) -> Bool {
        guard let host else { return false }
        return host == "huggingface.co" || host.hasSuffix(".huggingface.co")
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

    static func resumeURL(root: URL, identifier: String) -> URL {
        root.appendingPathComponent(".resume-\(identifier).data")
    }
    static func validateGGUF(_ url: URL, expectedBytes: Int64? = nil, expectedSHA256: String? = nil) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        if let expectedBytes {
            guard expectedBytes >= 0, size == UInt64(expectedBytes) else { throw ModelStorageError.sizeMismatch }
        }
        try validateGGUFHeader(handle, fileSize: size)
        if let expectedSHA256 {
            try handle.seek(toOffset: 0)
            var hasher = SHA256()
            while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
            let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            guard actual.caseInsensitiveCompare(expectedSHA256) == .orderedSame else {
                throw ModelStorageError.checksumMismatch
            }
        }
    }

    private static func validateGGUFHeader(_ handle: FileHandle, fileSize: UInt64) throws {
        try handle.seek(toOffset: 0)
        guard try readExact(handle, count: 4) == Data("GGUF".utf8) else { throw ModelStorageError.invalidFile }
        let version = try readUInt32(handle)
        guard version == 2 || version == 3 else { throw ModelStorageError.invalidFile }
        let tensorCount = try readUInt64(handle)
        let metadataCount = try readUInt64(handle)
        guard tensorCount > 0, metadataCount > 0, metadataCount <= 1_000_000 else {
            throw ModelStorageError.invalidFile
        }

        var architecture: String?
        for _ in 0..<metadataCount {
            let key = try readString(handle, fileSize: fileSize)
            let type = try readUInt32(handle)
            if key == "general.architecture" {
                guard type == 8 else { throw ModelStorageError.invalidFile }
                architecture = try readString(handle, fileSize: fileSize)
                guard !(architecture?.isEmpty ?? true) else { throw ModelStorageError.invalidFile }
            } else {
                try skipValue(handle, type: type, fileSize: fileSize)
            }
        }
        guard architecture != nil else { throw ModelStorageError.invalidFile }
    }

    private static func readExact(_ handle: FileHandle, count: Int) throws -> Data {
        guard let data = try handle.read(upToCount: count), data.count == count else {
            throw ModelStorageError.invalidFile
        }
        return data
    }

    private static func readUInt32(_ handle: FileHandle) throws -> UInt32 {
        let data = try readExact(handle, count: 4)
        return data.enumerated().reduce(UInt32.zero) { value, item in
            value | UInt32(item.element) << UInt32(item.offset * 8)
        }
    }

    private static func readUInt64(_ handle: FileHandle) throws -> UInt64 {
        let data = try readExact(handle, count: 8)
        return data.enumerated().reduce(UInt64.zero) { value, item in
            value | UInt64(item.element) << UInt64(item.offset * 8)
        }
    }

    private static func readString(_ handle: FileHandle, fileSize: UInt64) throws -> String {
        let length = try readUInt64(handle)
        guard length <= 16 * 1024 * 1024, length <= UInt64(Int.max) else {
            throw ModelStorageError.invalidFile
        }
        try ensureAvailable(handle, bytes: length, fileSize: fileSize)
        guard let data = try handle.read(upToCount: Int(length)),
              data.count == Int(length),
              let value = String(data: data, encoding: .utf8) else {
            throw ModelStorageError.invalidFile
        }
        return value
    }

    private static func skipValue(_ handle: FileHandle, type: UInt32, fileSize: UInt64) throws {
        switch type {
        case 0, 1, 7: try skipBytes(handle, count: 1, fileSize: fileSize)
        case 2, 3: try skipBytes(handle, count: 2, fileSize: fileSize)
        case 4, 5, 6: try skipBytes(handle, count: 4, fileSize: fileSize)
        case 8: _ = try readString(handle, fileSize: fileSize)
        case 9:
            let elementType = try readUInt32(handle)
            let count = try readUInt64(handle)
            guard count <= 1_000_000 else { throw ModelStorageError.invalidFile }
            for _ in 0..<count { try skipValue(handle, type: elementType, fileSize: fileSize) }
        case 10, 11, 12: try skipBytes(handle, count: 8, fileSize: fileSize)
        default: throw ModelStorageError.invalidFile
        }
    }

    private static func skipBytes(_ handle: FileHandle, count: UInt64, fileSize: UInt64) throws {
        try ensureAvailable(handle, bytes: count, fileSize: fileSize)
        try handle.seek(toOffset: handle.offsetInFile + count)
    }

    private static func ensureAvailable(_ handle: FileHandle, bytes: UInt64, fileSize: UInt64) throws {
        guard bytes <= fileSize, handle.offsetInFile <= fileSize - bytes else {
            throw ModelStorageError.invalidFile
        }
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
    private var activeResumeURL: URL?
    private let redirectDelegate = HFDownloadDelegate()
    private lazy var session: URLSession = .init(configuration: .default, delegate: redirectDelegate, delegateQueue: nil)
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

    func download(repository: String, revision: String, filename: String, expectedBytes: Int64? = nil, expectedSHA256: String? = nil) {
        do {
            guard task == nil else { throw ModelStorageError.busy }
            let url = try ModelPaths.downloadURL(repository: repository, revision: revision, filename: filename)
            let id = ModelPaths.identifier(repository: repository, revision: revision, filename: filename)
            guard !models.contains(where: { $0.id == id }) else { throw ModelStorageError.alreadyInstalled }
            let staging = root.appendingPathComponent(".partial-" + UUID().uuidString, isDirectory: true)
            let destination = root.appendingPathComponent(id, isDirectory: true)
            let resumeURL = ModelPaths.resumeURL(root: root, identifier: id)
            let resumeData = try? Data(contentsOf: resumeURL)
            error = nil
            activeFilename = filename
            progress = nil
            activeResumeURL = resumeURL
            let completion: @Sendable (URL?, URLResponse?, Error?) -> Void = { [weak self] temporary, response, failure in
                // URLSession temporary files must be moved before this callback returns.
                let result = Result {
                    if let failure { throw failure }
                    guard let http = response as? HTTPURLResponse else { throw HubError.invalidResponse }
                    guard (200..<300).contains(http.statusCode) else { throw HubError.http(http.statusCode) }
                    guard let temporary else { throw ModelStorageError.invalidFile }
                    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
                    do {
                        try ModelPaths.validateGGUF(temporary, expectedBytes: expectedBytes, expectedSHA256: expectedSHA256)
                        let weights = staging.appendingPathComponent("model.gguf")
                        try FileManager.default.moveItem(at: temporary, to: weights)
                        let size = try weights.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                        let metadata = InstalledModel(id: id, repository: repository, revision: revision, filename: filename, bytes: Int64(size))
                        try JSONEncoder().encode(metadata).write(to: staging.appendingPathComponent("metadata.json"), options: .atomic)
                        try FileManager.default.moveItem(at: staging, to: destination)
                        try? FileManager.default.removeItem(at: resumeURL)
                    } catch {
                        try? FileManager.default.removeItem(at: staging)
                        throw error
                    }
                }
                Task { @MainActor in
                    guard let self else { return }
                    self.observation = nil
                    self.task = nil
                    self.activeResumeURL = nil
                    self.activeFilename = nil
                    self.progress = nil
                    if case .failure(let failure) = result, (failure as NSError).code != NSURLErrorCancelled {
                        self.error = failure.localizedDescription
                    }
                    self.reload()
                }
            }
            let download: URLSessionDownloadTask
            if let resumeData, !resumeData.isEmpty {
                download = session.downloadTask(withResumeData: resumeData, completionHandler: completion)
            } else {
                var request = URLRequest(url: url)
                if let token = try? HFTokenStore().read() {
                    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                }
                download = session.downloadTask(with: request, completionHandler: completion)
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

    func cancel() {
        guard let task else { return }
        let resumeURL = activeResumeURL
        task.cancel { [weak self] data in
            guard let data, !data.isEmpty, let resumeURL else { return }
            do {
                try data.write(to: resumeURL, options: .atomic)
            } catch {
                Task { @MainActor [weak self] in self?.error = error.localizedDescription }
            }
        }
    }

    func remove(_ model: InstalledModel) {
        guard !lockedIDs.contains(model.id) else { error = "Modèle en cours d’utilisation."; return }
        guard models.contains(where: { $0.id == model.id }) else { return }
        do {
            try FileManager.default.removeItem(at: root.appendingPathComponent(model.id))
            reload()
        } catch { self.error = error.localizedDescription }
    }
}
