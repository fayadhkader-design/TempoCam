import Foundation
import SwiftData

enum InstrumentCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case guitar = "Guitar"
    case piano = "Piano"
    case vocals = "Vocals"
    case violin = "Violin"
    case drums = "Drums"
    case bass = "Bass"
    case wind = "Winds"
    case other = "Instrument"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .guitar: return "guitars"
        case .piano: return "pianokeys"
        case .vocals: return "mic"
        case .violin: return "music.note"
        case .drums: return "waveform.path.ecg"
        case .bass: return "guitars"
        case .wind: return "wind"
        case .other: return "metronome"
        }
    }

    var prefersPitchMeter: Bool {
        switch self {
        case .vocals, .violin, .wind, .guitar, .bass:
            return true
        case .piano, .drums, .other:
            return false
        }
    }

    var prefersSingingMode: Bool {
        self == .vocals
    }
}

enum StudioCaptureMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case timelapse = "Timelapse"
    case cleanTake = "Clean Take"
    case sing = "Sing"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .timelapse: return "Timelapse"
        case .cleanTake: return "Take"
        case .sing: return "Sing"
        }
    }

    var symbolName: String {
        switch self {
        case .timelapse: return "timelapse"
        case .cleanTake: return "video"
        case .sing: return "mic"
        }
    }
}

enum ReelLayoutStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case sideBySide = "Split"
    case topBottom = "Stacked"
    case montage = "Montage"

    var id: String { rawValue }
}

@Model
final class PracticePiece {
    var id: UUID
    var title: String
    var artistOrComposer: String
    var instrumentRaw: String
    var currentBPM: Int
    var targetBPM: Int
    var startingBPM: Int
    var lyricsOrNotes: String
    var createdAt: Date
    var lastPracticedAt: Date?
    var ghostFrameRelativePath: String?
    var isArchived: Bool

    @Relationship(deleteRule: .cascade, inverse: \PracticeSession.piece)
    var sessions: [PracticeSession]

    @Relationship(deleteRule: .cascade, inverse: \PracticeTake.piece)
    var takes: [PracticeTake]

    init(
        id: UUID = UUID(),
        title: String,
        artistOrComposer: String = "",
        instrument: InstrumentCategory = .guitar,
        startingBPM: Int = AppConstants.Audio.defaultBPM,
        currentBPM: Int = AppConstants.Audio.defaultBPM,
        targetBPM: Int = 120,
        lyricsOrNotes: String = "",
        createdAt: Date = .now,
        lastPracticedAt: Date? = nil,
        ghostFrameRelativePath: String? = nil,
        isArchived: Bool = false
    ) {
        self.id = id
        self.title = title
        self.artistOrComposer = artistOrComposer
        self.instrumentRaw = instrument.rawValue
        self.startingBPM = startingBPM
        self.currentBPM = currentBPM
        self.targetBPM = targetBPM
        self.lyricsOrNotes = lyricsOrNotes
        self.createdAt = createdAt
        self.lastPracticedAt = lastPracticedAt
        self.ghostFrameRelativePath = ghostFrameRelativePath
        self.isArchived = isArchived
        self.sessions = []
        self.takes = []
    }

    var instrument: InstrumentCategory {
        get { InstrumentCategory(rawValue: instrumentRaw) ?? .other }
        set { instrumentRaw = newValue.rawValue }
    }

    var sortedTakes: [PracticeTake] {
        takes.sorted { $0.recordedAt < $1.recordedAt }
    }

    var sortedSessions: [PracticeSession] {
        sessions.sorted { $0.startedAt > $1.startedAt }
    }

    var dayOneTake: PracticeTake? {
        sortedTakes.first
    }

    var latestTake: PracticeTake? {
        sortedTakes.last
    }

    var totalActiveSeconds: TimeInterval {
        sessions.reduce(0) { $0 + $1.activeSeconds }
    }

    var totalElapsedSeconds: TimeInterval {
        sessions.reduce(0) { $0 + $1.totalSeconds }
    }

    var dayCountSinceStart: Int {
        let start = Calendar.current.startOfDay(for: createdAt)
        let today = Calendar.current.startOfDay(for: .now)
        let days = Calendar.current.dateComponents([.day], from: start, to: today).day ?? 0
        return max(1, days + 1)
    }

    var ghostImageURL: URL? {
        guard let rel = ghostFrameRelativePath, !rel.isEmpty else { return nil }
        return AppConstants.Storage.ghostsDirectory.appendingPathComponent(rel)
    }
}

@Model
final class PracticeSession {
    var id: UUID
    var startedAt: Date
    var totalSeconds: TimeInterval
    var activeSeconds: TimeInterval
    var bpm: Int
    var modeRaw: String
    var avgIntonationAccuracy: Double?
    var timelapseRelativePath: String?
    var notes: String
    var piece: PracticePiece?

    init(
        id: UUID = UUID(),
        startedAt: Date = .now,
        totalSeconds: TimeInterval,
        activeSeconds: TimeInterval,
        bpm: Int,
        mode: StudioCaptureMode = .timelapse,
        avgIntonationAccuracy: Double? = nil,
        timelapseRelativePath: String? = nil,
        notes: String = "",
        piece: PracticePiece? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.totalSeconds = max(1, totalSeconds)
        self.activeSeconds = min(max(0, activeSeconds), max(1, totalSeconds))
        self.bpm = bpm
        self.modeRaw = mode.rawValue
        self.avgIntonationAccuracy = avgIntonationAccuracy
        self.timelapseRelativePath = timelapseRelativePath
        self.notes = notes
        self.piece = piece
    }

    var mode: StudioCaptureMode {
        get { StudioCaptureMode(rawValue: modeRaw) ?? .timelapse }
        set { modeRaw = newValue.rawValue }
    }

    var activeRatio: Double {
        guard totalSeconds > 0 else { return 0 }
        return min(1.0, max(0.0, activeSeconds / totalSeconds))
    }

    var timelapseURL: URL? {
        guard let rel = timelapseRelativePath, !rel.isEmpty else { return nil }
        return AppConstants.Storage.timelapsesDirectory.appendingPathComponent(rel)
    }
}

@Model
final class PracticeTake {
    var id: UUID
    var recordedAt: Date
    var dayNumber: Int
    var bpm: Int
    var durationSeconds: TimeInterval
    var videoRelativePath: String
    var thumbnailRelativePath: String?
    var isCleanTake: Bool
    var wasClapTriggered: Bool
    var avgIntonationCents: Double?
    var note: String
    var piece: PracticePiece?

    init(
        id: UUID = UUID(),
        recordedAt: Date = .now,
        dayNumber: Int = 1,
        bpm: Int = AppConstants.Audio.defaultBPM,
        durationSeconds: TimeInterval = 15,
        videoRelativePath: String,
        thumbnailRelativePath: String? = nil,
        isCleanTake: Bool = true,
        wasClapTriggered: Bool = false,
        avgIntonationCents: Double? = nil,
        note: String = "",
        piece: PracticePiece? = nil
    ) {
        self.id = id
        self.recordedAt = recordedAt
        self.dayNumber = max(1, dayNumber)
        self.bpm = bpm
        self.durationSeconds = max(1, durationSeconds)
        self.videoRelativePath = videoRelativePath
        self.thumbnailRelativePath = thumbnailRelativePath
        self.isCleanTake = isCleanTake
        self.wasClapTriggered = wasClapTriggered
        self.avgIntonationCents = avgIntonationCents
        self.note = note
        self.piece = piece
    }

    var videoURL: URL {
        AppConstants.Storage.takesDirectory.appendingPathComponent(videoRelativePath)
    }

    var thumbnailURL: URL? {
        guard let rel = thumbnailRelativePath, !rel.isEmpty else { return nil }
        return AppConstants.Storage.takesDirectory.appendingPathComponent(rel)
    }
}
