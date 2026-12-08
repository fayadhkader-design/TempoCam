import Foundation

struct StorageUsageReport: Sendable, Equatable {
    let takesBytes: Int64
    let timelapsesBytes: Int64
    let exportsBytes: Int64
    let ghostsBytes: Int64

    var totalBytes: Int64 {
        takesBytes + timelapsesBytes + exportsBytes + ghostsBytes
    }

    var formattedTotal: String {
        Self.formatBytes(totalBytes)
    }

    var formattedExports: String {
        Self.formatBytes(exportsBytes)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    static let empty = StorageUsageReport(takesBytes: 0, timelapsesBytes: 0, exportsBytes: 0, ghostsBytes: 0)
}

/// Inspects on-device recording footprint and automatically prunes stale temporary exports.
enum MediaStorageManager {
    static func directorySizeBytes(at directory: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else {
                continue
            }
            total += Int64(size)
        }
        return total
    }

    static func computeUsage() -> StorageUsageReport {
        StorageUsageReport(
            takesBytes: directorySizeBytes(at: AppConstants.Storage.takesDirectory),
            timelapsesBytes: directorySizeBytes(at: AppConstants.Storage.timelapsesDirectory),
            exportsBytes: directorySizeBytes(at: AppConstants.Storage.exportsDirectory),
            ghostsBytes: directorySizeBytes(at: AppConstants.Storage.ghostsDirectory)
        )
    }

    /// Removes temporary exported reels/stickers older than `olderThanHours` so cache never grows unbounded.
    @discardableResult
    static func pruneStaleExports(
        in directory: URL = AppConstants.Storage.exportsDirectory,
        olderThanHours: Double = 24,
        referenceDate: Date = .now
    ) -> Int {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        let cutoff = referenceDate.addingTimeInterval(-max(0, olderThanHours) * 3600.0)
        var removed = 0
        for fileURL in items {
            guard let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true else {
                continue
            }
            let modified = values.contentModificationDate ?? .distantPast
            if modified < cutoff {
                if (try? FileManager.default.removeItem(at: fileURL)) != nil {
                    removed += 1
                }
            }
        }
        return removed
    }

    /// Deletes all cached temporary exports immediately and returns bytes reclaimed.
    @discardableResult
    static func clearExports(in directory: URL = AppConstants.Storage.exportsDirectory) -> Int64 {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var reclaimed: Int64 = 0
        for fileURL in items {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let size = Int64(values?.fileSize ?? 0)
            if (try? FileManager.default.removeItem(at: fileURL)) != nil {
                reclaimed += size
            }
        }
        return reclaimed
    }
}
