import Foundation

enum SyncFileStoreError: Error, LocalizedError {
    case unavailable
    case coordinationFailed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "iCloud Drive is unavailable."
        case .coordinationFailed(let message):
            message
        }
    }
}

struct SyncFileReadResult {
    enum Issue: Equatable {
        case damaged
        case unsupportedFormat(Int)
    }

    var snapshot: SyncSnapshot?
    var issue: Issue?
    var hasConflicts: Bool
}

@MainActor
protocol SyncFileStore: AnyObject {
    var isAvailable: Bool { get }
    var directoryURL: URL? { get }
    func read() throws -> SyncFileReadResult
    func write(_ snapshot: SyncSnapshot) throws
}

@MainActor
final class UnavailableSyncFileStore: SyncFileStore {
    var isAvailable: Bool { false }
    var directoryURL: URL? { nil }

    func read() throws -> SyncFileReadResult {
        throw SyncFileStoreError.unavailable
    }

    func write(_ snapshot: SyncSnapshot) throws {
        throw SyncFileStoreError.unavailable
    }
}

@MainActor
final class InMemorySyncFileStore: SyncFileStore {
    var isAvailable: Bool
    var directoryURL: URL? { nil }
    private(set) var snapshot: SyncSnapshot?
    private(set) var conflictCopies: [SyncSnapshot]
    private(set) var readCount = 0
    private(set) var writeCount = 0
    private var pendingConflictCount = 0

    init(
        isAvailable: Bool = true,
        snapshot: SyncSnapshot? = nil,
        conflictCopies: [SyncSnapshot] = []
    ) {
        self.isAvailable = isAvailable
        self.snapshot = snapshot
        self.conflictCopies = conflictCopies
    }

    func read() throws -> SyncFileReadResult {
        guard isAvailable else { throw SyncFileStoreError.unavailable }
        readCount += 1
        pendingConflictCount = conflictCopies.count
        let snapshots = [snapshot].compactMap { $0 } + conflictCopies
        let merged = snapshots.reduce(nil as SyncSnapshot?) { current, next in
            guard let current else { return next }
            return SyncMerger.merge(current, next)
        }
        if let newer = snapshots.first(where: { $0.formatVersion > SyncSnapshot.currentFormatVersion }) {
            return SyncFileReadResult(
                snapshot: newer,
                issue: .unsupportedFormat(newer.formatVersion),
                hasConflicts: pendingConflictCount > 0
            )
        }
        return SyncFileReadResult(
            snapshot: merged,
            issue: nil,
            hasConflicts: pendingConflictCount > 0
        )
    }

    func write(_ snapshot: SyncSnapshot) throws {
        guard isAvailable else { throw SyncFileStoreError.unavailable }
        self.snapshot = snapshot
        writeCount += 1
        if pendingConflictCount > 0 {
            conflictCopies.removeFirst(min(pendingConflictCount, conflictCopies.count))
        }
        pendingConflictCount = 0
    }
}

@MainActor
final class ICloudDriveSyncFileStore: SyncFileStore {
    private let fileManager: FileManager
    private let directory: URL
    private let now: () -> Date
    private var pendingConflictCopies: [URL] = []
    private var pendingConflictVersions: [NSFileVersion] = []
    private(set) var writeCount = 0

    var directoryURL: URL? { directory }

    var isAvailable: Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(
            atPath: directory.deletingLastPathComponent().path,
            isDirectory: &isDirectory
        ) && isDirectory.boolValue
    }

    var fileURL: URL {
        directory.appendingPathComponent("Crewbase.json", isDirectory: false)
    }

    init(
        directory: URL,
        fileManager: FileManager = .default,
        now: @escaping () -> Date = Date.init
    ) {
        self.directory = directory
        self.fileManager = fileManager
        self.now = now
    }

    static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Mobile Documents", isDirectory: true)
            .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
            .appendingPathComponent("Crewbase", isDirectory: true)
    }

    func read() throws -> SyncFileReadResult {
        guard isAvailable else { throw SyncFileStoreError.unavailable }
        guard fileManager.fileExists(atPath: directory.path) else {
            pendingConflictCopies = []
            pendingConflictVersions = []
            return SyncFileReadResult(snapshot: nil, issue: nil, hasConflicts: false)
        }

        pendingConflictCopies = conflictCopyURLs(in: directory)
        pendingConflictVersions = (NSFileVersion.unresolvedConflictVersionsOfItem(at: fileURL) ?? [])
            .sorted { $0.url.path < $1.url.path }
        var snapshots: [SyncSnapshot] = []
        var issue: SyncFileReadResult.Issue?
        let candidateURLs = [
            fileManager.fileExists(atPath: fileURL.path) ? [fileURL] : [],
            pendingConflictCopies,
            pendingConflictVersions.map(\.url),
        ].flatMap { $0 }
        var damagedURLs: [URL] = []

        for url in candidateURLs {
            do {
                let data = try coordinatedRead(at: url)
                let version = try JSONDecoder.syncDecoder().decode(FormatVersion.self, from: data).formatVersion
                guard version <= SyncSnapshot.currentFormatVersion else {
                    return SyncFileReadResult(
                        snapshot: nil,
                        issue: .unsupportedFormat(version),
                        hasConflicts: !pendingConflictCopies.isEmpty || !pendingConflictVersions.isEmpty
                    )
                }
                guard version == SyncSnapshot.currentFormatVersion else {
                    throw DecodingError.dataCorrupted(
                        .init(codingPath: [], debugDescription: "Unsupported sync format version \(version).")
                    )
                }
                let snapshot = try JSONDecoder.syncDecoder().decode(SyncSnapshot.self, from: data)
                snapshots.append(snapshot)
            } catch {
                damagedURLs.append(url)
                issue = .damaged
            }
        }
        for url in damagedURLs where url == fileURL || pendingConflictCopies.contains(url) {
            try archiveDamagedFile(at: url, directory: directory)
            pendingConflictCopies.removeAll { $0 == url }
        }

        let merged = snapshots.reduce(nil as SyncSnapshot?) { current, next in
            guard let current else { return next }
            return SyncMerger.merge(current, next)
        }
        return SyncFileReadResult(
            snapshot: merged,
            issue: issue,
            hasConflicts: !pendingConflictCopies.isEmpty || !pendingConflictVersions.isEmpty
        )
    }

    func write(_ snapshot: SyncSnapshot) throws {
        guard isAvailable else { throw SyncFileStoreError.unavailable }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder.syncEncoder().encode(snapshot)
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(
            writingItemAt: fileURL,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedURL in
            do {
                try data.write(to: coordinatedURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let coordinationError {
            throw SyncFileStoreError.coordinationFailed(coordinationError.localizedDescription)
        }
        if let writeError { throw writeError }

        writeCount += 1
        for url in pendingConflictCopies {
            try coordinatedRemove(at: url)
        }
        for version in pendingConflictVersions {
            version.isResolved = true
        }
        if !pendingConflictVersions.isEmpty {
            try NSFileVersion.removeOtherVersionsOfItem(at: fileURL)
        }
        pendingConflictCopies = []
        pendingConflictVersions = []
    }

    private func conflictCopyURLs(in directory: URL) -> [URL] {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else { return [] }
        return urls.filter { url in
            let name = url.lastPathComponent
            guard name != "Crewbase.json", !name.hasPrefix("Crewbase (damaged ") else { return false }
            return name.range(of: #"^Crewbase (?:\d+|\(.+\))\.json$"#, options: .regularExpression) != nil
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func coordinatedRead(at url: URL) throws -> Data {
        var coordinationError: NSError?
        var readError: Error?
        var result: Data?
        NSFileCoordinator().coordinate(
            readingItemAt: url,
            options: [],
            error: &coordinationError
        ) { coordinatedURL in
            do {
                result = try Data(contentsOf: coordinatedURL)
            } catch {
                readError = error
            }
        }
        if let coordinationError {
            throw SyncFileStoreError.coordinationFailed(coordinationError.localizedDescription)
        }
        if let readError { throw readError }
        guard let result else {
            throw SyncFileStoreError.coordinationFailed("The sync file could not be read.")
        }
        return result
    }

    private func coordinatedRemove(at url: URL) throws {
        var coordinationError: NSError?
        var removeError: Error?
        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forDeleting,
            error: &coordinationError
        ) { coordinatedURL in
            do {
                try fileManager.removeItem(at: coordinatedURL)
            } catch {
                removeError = error
            }
        }
        if let coordinationError {
            throw SyncFileStoreError.coordinationFailed(coordinationError.localizedDescription)
        }
        if let removeError { throw removeError }
    }

    private func archiveDamagedFile(at url: URL, directory: URL) throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        let baseName = "Crewbase (damaged \(formatter.string(from: now()))).json"
        var destination = directory.appendingPathComponent(baseName)
        var suffix = 2
        while fileManager.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent(
                "Crewbase (damaged \(formatter.string(from: now())) \(suffix)).json"
            )
            suffix += 1
        }
        var coordinationError: NSError?
        var moveError: Error?
        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forMoving,
            error: &coordinationError
        ) { coordinatedURL in
            do {
                try fileManager.moveItem(at: coordinatedURL, to: destination)
            } catch {
                moveError = error
            }
        }
        if let coordinationError {
            throw SyncFileStoreError.coordinationFailed(coordinationError.localizedDescription)
        }
        if let moveError { throw moveError }
    }

    private struct FormatVersion: Decodable {
        var formatVersion: Int
    }
}

extension JSONEncoder {
    static func syncEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ISO8601.string(from: date))
        }
        return encoder
    }
}

extension JSONDecoder {
    static func syncDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = ISO8601.date(from: value) { return date }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date: \(value)"
            )
        }
        return decoder
    }
}
