import Foundation

enum AppConstants {
    static let appName = "TempoCam"
    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.fayadhkader.tempocam"
    static let cloudKitContainerID = "iCloud.com.fayadhkader.tempocam"
    static let appGroupID = TempoWidgetConstants.appGroupID
    static let practiceDeepLinkURL = TempoWidgetConstants.practiceDeepLinkURL

    enum StoreKit {
        static let annualProductID = "tempocam_pro_annual"
        static let monthlyProductID = "tempocam_pro_monthly"
        static let allProductIDs: [String] = [annualProductID, monthlyProductID]
        static let freePieceLimit = 1
    }

    enum Audio {
        static let defaultGateThresholdDB: Float = -38.0
        static let gateHoldDuration: TimeInterval = 1.6
        static let minBPM = 40
        static let maxBPM = 220
        static let defaultBPM = 96
        static let pitchConfidenceThreshold: Float = 0.78
        static let inTuneCentsTolerance: Double = 12.0
    }

    enum Capture {
        static let timelapseFrameIntervalSeconds: Double = 1.0
        static let timelapseOutputFPS: Int32 = 15
        static let maxCleanTakeDurationSeconds: TimeInterval = 60.0
        static let defaultGhostOpacity: Double = 0.28
    }

    enum Storage {
        static var mediaRootDirectory: URL {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dir = base.appendingPathComponent("TempoCamMedia", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }

        static var takesDirectory: URL {
            let dir = mediaRootDirectory.appendingPathComponent("Takes", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }

        static var timelapsesDirectory: URL {
            let dir = mediaRootDirectory.appendingPathComponent("Timelapses", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }

        static var ghostsDirectory: URL {
            let dir = mediaRootDirectory.appendingPathComponent("Ghosts", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }

        static var exportsDirectory: URL {
            let dir = mediaRootDirectory.appendingPathComponent("Exports", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
    }

    enum Links {
        static let supportEmail = "fayadhkader@gmail.com"
        static let repoURL = URL(string: "https://github.com/fayadhkader-design/TempoCam")!
        static let privacyPolicyURL = URL(string: "https://fayadhkader-design.github.io/TempoCam/privacy.html")!
        static let supportURL = URL(string: "https://fayadhkader-design.github.io/TempoCam/support.html")!
    }
}
