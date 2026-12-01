import Darwin
import Foundation

/// Moves only the shipped model and its Hub metadata, leaving other models untouched.
enum ModelStorageMigration {
    enum Outcome: Equatable { case moved, copied, alreadyPresent, noSource }

    /// HubApi appends `models/<repo>` to this base.
    static var downloadBase: URL {
        #if DEBUG
        if ProcessInfo.processInfo.environment["SOTTO_TESTING"] == "1",
           let path = ProcessInfo.processInfo.environment["SOTTO_HELPER_TEST_DOWNLOAD_BASE"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sotto/Models", isDirectory: true)
    }

    static var destinationRepo: URL {
        downloadBase.appendingPathComponent("models/argmaxinc/whisperkit-coreml", isDirectory: true)
    }

    static var sourceRepo: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
        return documents.appendingPathComponent("huggingface/models/argmaxinc/whisperkit-coreml", isDirectory: true)
    }

    static var sourceTokenizer: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
        return documents.appendingPathComponent("huggingface/models/openai/whisper-large-v3", isDirectory: true)
    }

    /// The tokenizer cache can be shared with other models, so copy its verified files rather than moving it.
    static func copyTokenizer(oldFolder: URL, newFolder: URL, manifest: PinnedTokenizerStore.Manifest) throws -> Outcome {
        let fm = FileManager.default
        if PinnedTokenizerStore.isVerified(folder: newFolder, manifest: manifest) { return .alreadyPresent }
        guard !fm.fileExists(atPath: newFolder.path) else { throw CocoaError(.fileWriteFileExists) }
        guard PinnedTokenizerStore.isVerified(folder: oldFolder, manifest: manifest) else { return .noSource }
        let parent = newFolder.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".tokenizer-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        for file in manifest.files {
            try fm.copyItem(at: oldFolder.appendingPathComponent(file.path), to: staging.appendingPathComponent(file.path))
        }
        guard PinnedTokenizerStore.isVerified(folder: staging, manifest: manifest) else { throw CocoaError(.fileReadCorruptFile) }
        try renameOnVolume(staging, newFolder)
        return .copied
    }

    static func migrate(
        oldRepo: URL,
        newRepo: URL,
        variant: String,
        rename: (URL, URL) throws -> Void = renameOnVolume
    ) throws -> Outcome {
        let fm = FileManager.default
        let oldModel = oldRepo.appendingPathComponent(variant, isDirectory: true)
        let newModel = newRepo.appendingPathComponent(variant, isDirectory: true)
        guard !fm.fileExists(atPath: newModel.path) else { return .alreadyPresent }
        guard fm.fileExists(atPath: oldModel.path) else { return .noSource }

        let metadataPath = ".cache/huggingface/download/\(variant)"
        let oldMetadata = oldRepo.appendingPathComponent(metadataPath, isDirectory: true)
        let newMetadata = newRepo.appendingPathComponent(metadataPath, isDirectory: true)
        let hasMetadata = fm.fileExists(atPath: oldMetadata.path)
        if hasMetadata && fm.fileExists(atPath: newMetadata.path) {
            throw CocoaError(.fileWriteFileExists)
        }
        try fm.createDirectory(at: newRepo, withIntermediateDirectories: true)
        if hasMetadata {
            try fm.createDirectory(at: newMetadata.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try rename(oldModel, newModel)
        if hasMetadata {
            do {
                try rename(oldMetadata, newMetadata)
            } catch {
                do { try rename(newModel, oldModel) }
                catch { throw MigrationError.rollbackFailed(error) }
                throw error
            }
        }
        return .moved
    }

    enum MigrationError: Error { case rollbackFailed(Error) }

    static func renameOnVolume(_ from: URL, _ to: URL) throws {
        let status = from.withUnsafeFileSystemRepresentation { source in
            to.withUnsafeFileSystemRepresentation { destination in
                renamex_np(source, destination, UInt32(RENAME_EXCL))
            }
        }
        if status != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}
