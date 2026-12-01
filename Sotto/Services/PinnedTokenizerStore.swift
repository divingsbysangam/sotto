import CryptoKit
import Foundation
@preconcurrency import WhisperKit

/// Loads only a verified tokenizer revision. A helper never downloads missing files.
enum PinnedTokenizerStore {
    struct Manifest: Decodable {
        struct File: Decodable { let path: String; let size: Int; let sha256: String }
        let repo: String
        let revision: String
        let files: [File]
    }
    static let repository = "openai/whisper-large-v3"
    static let filenames: Set<String> = ["config.json", "tokenizer.json", "tokenizer_config.json"]

    static func manifest(at url: URL?) throws -> Manifest {
        guard let url, let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.repo == repository,
              manifest.revision.count == 40,
              manifest.revision.allSatisfy({ "0123456789abcdef".contains($0) }),
              manifest.files.count == filenames.count,
              Set(manifest.files.map(\.path)) == filenames,
              manifest.files.allSatisfy({ $0.size > 0 && $0.sha256.count == 64 && $0.sha256.allSatisfy { "0123456789abcdef".contains($0) } }) else {
            throw LocalTranscriptionError.modelUnavailable("The pinned tokenizer manifest is missing or invalid.")
        }
        return manifest
    }

    static func folder(downloadBase: URL?) -> URL {
        let base = downloadBase ?? (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
            .appendingPathComponent("huggingface")
        return base.appendingPathComponent("models/\(repository)", isDirectory: true)
    }

    static func isVerified(folder: URL, manifest: Manifest) -> Bool {
        manifest.files.allSatisfy { file in
            let url = folder.appendingPathComponent(file.path)
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count == file.size else { return false }
            return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == file.sha256
        }
    }

    static func prepare(downloadBase: URL?, manifestURL: URL?, allowDownload: Bool) async throws -> URL {
        let pinned = try manifest(at: manifestURL)
        let directory = folder(downloadBase: downloadBase)
        if isVerified(folder: directory, manifest: pinned) { return directory }
        guard allowDownload else {
            throw LocalTranscriptionError.modelUnavailable("The verified tokenizer is unavailable.")
        }
        let hub = HubApiWrapper(downloadBase: downloadBase)
        let repo = HubApiWrapper.Repo(id: pinned.repo, type: .models)
        _ = try await hub.snapshot(from: repo, revision: pinned.revision, matching: pinned.files.map(\.path))
        guard isVerified(folder: directory, manifest: pinned) else {
            throw LocalTranscriptionError.modelUnavailable("The tokenizer files do not match their pinned checksums.")
        }
        return directory
    }
}
