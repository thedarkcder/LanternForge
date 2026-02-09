import Foundation

public struct BuildPaths: Sendable {
    public let buildRoot: URL
    public let repoRoot: URL
    public let derivedDataPath: URL
    public let logsPath: URL
    public let metadataPath: URL
}

public final class BuildStorage {
    private let fileManager = FileManager.default
    private let config: ServerConfig

    public init(config: ServerConfig) {
        self.config = config
    }

    public func preparePaths(for buildID: String) throws -> BuildPaths {
        let buildRoot = config.workingRoot.appendingPathComponent("codex-builds", isDirectory: true)
            .appendingPathComponent(buildID, isDirectory: true)
        let repoRoot = buildRoot.appendingPathComponent("repo", isDirectory: true)

        let derivedDataPath: URL
        if config.derivedDataMode == .shared {
            derivedDataPath = config.workingRoot.appendingPathComponent("codex-derived-data", isDirectory: true)
        } else {
            derivedDataPath = buildRoot.appendingPathComponent("DerivedData", isDirectory: true)
        }

        let logsPath = config.workingRoot.appendingPathComponent("codex-logs", isDirectory: true)
            .appendingPathComponent("\(buildID).log")

        let metadataPath = config.workingRoot.appendingPathComponent("codex-metadata", isDirectory: true)
            .appendingPathComponent("\(buildID).json")

        try fileManager.createDirectory(at: repoRoot, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: derivedDataPath, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: logsPath.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: metadataPath.deletingLastPathComponent(), withIntermediateDirectories: true)

        return BuildPaths(
            buildRoot: buildRoot,
            repoRoot: repoRoot,
            derivedDataPath: derivedDataPath,
            logsPath: logsPath,
            metadataPath: metadataPath
        )
    }

    public func persistLog(_ log: String, at path: URL) throws {
        try log.data(using: .utf8)?.write(to: path, options: .atomic)
    }

    public func persistMetadata(_ record: BuildRecord, at path: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        try data.write(to: path, options: .atomic)
    }

    public func applyRetentionPolicy() {
        switch config.retentionMode {
        case .none:
            deleteDirectoryIfPresent(config.workingRoot.appendingPathComponent("codex-logs", isDirectory: true))
            deleteDirectoryIfPresent(config.workingRoot.appendingPathComponent("codex-metadata", isDirectory: true))
        case .timeBased:
            pruneByTime()
        case .countBased:
            pruneByCount()
        }
    }

    private func pruneByTime() {
        let hours = max(1, config.retentionValue)
        let threshold = Date().addingTimeInterval(TimeInterval(-(hours * 3600)))
        let metadataDir = config.workingRoot.appendingPathComponent("codex-metadata", isDirectory: true)
        prune(directory: metadataDir, olderThan: threshold)
        let logsDir = config.workingRoot.appendingPathComponent("codex-logs", isDirectory: true)
        prune(directory: logsDir, olderThan: threshold)
    }

    private func pruneByCount() {
        let metadataDir = config.workingRoot.appendingPathComponent("codex-metadata", isDirectory: true)
        pruneToCount(directory: metadataDir, maxCount: config.retentionValue)
        let logsDir = config.workingRoot.appendingPathComponent("codex-logs", isDirectory: true)
        pruneToCount(directory: logsDir, maxCount: config.retentionValue)
    }

    private func prune(directory: URL, olderThan threshold: Date) {
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles) else {
            return
        }

        for file in files {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey]),
                  let modified = values.contentModificationDate,
                  modified < threshold
            else {
                continue
            }

            try? fileManager.removeItem(at: file)
        }
    }

    private func pruneToCount(directory: URL, maxCount: Int) {
        guard maxCount > 0,
              let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)
        else {
            return
        }

        let sorted = files.sorted { lhs, rhs in
            let leftDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rightDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return leftDate > rightDate
        }

        guard sorted.count > maxCount else {
            return
        }

        for file in sorted[maxCount...] {
            try? fileManager.removeItem(at: file)
        }
    }

    private func deleteDirectoryIfPresent(_ url: URL) {
        if fileManager.fileExists(atPath: url.path) {
            try? fileManager.removeItem(at: url)
        }
    }
}
