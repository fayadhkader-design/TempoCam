import Foundation
import SwiftData

@MainActor
enum SampleStudioSeeder {
    static func seedIfNeeded(into context: ModelContext, force: Bool = false) async {
        let descriptor = FetchDescriptor<PracticePiece>()
        let existingCount = (try? context.fetchCount(descriptor)) ?? 0
        guard force || existingCount == 0 else { return }

        let calendar = Calendar.current
        let now = Date.now

        let guitarStart = calendar.date(byAdding: .day, value: -18, to: now) ?? now
        let vocalStart = calendar.date(byAdding: .day, value: -11, to: now) ?? now
        let pianoStart = calendar.date(byAdding: .day, value: -28, to: now) ?? now

        let neon = PracticePiece(
            title: "Neon (Acoustic Intro)",
            artistOrComposer: "John Mayer",
            instrument: .guitar,
            startingBPM: 76,
            currentBPM: 102,
            targetBPM: 108,
            lyricsOrNotes: "Tuning: Drop C (C A D G B E)\nThumb slap on beats 1 and 3\nKeep index finger relaxed on the 5th-fret pull-off",
            createdAt: guitarStart,
            lastPracticedAt: now
        )

        let vienna = PracticePiece(
            title: "Vienna — Chorus Bridge",
            artistOrComposer: "Billy Joel",
            instrument: .vocals,
            startingBPM: 62,
            currentBPM: 66,
            targetBPM: 66,
            lyricsOrNotes: "Slow down you crazy child\nYou're so ambitious for a juvenile\nBut then if you're so smart tell me\nWhy are you still so afraid?\n\nWhere's the fire, what's the hurry about?\nYou better cool it off before you burn it out",
            createdAt: vocalStart,
            lastPracticedAt: calendar.date(byAdding: .day, value: -1, to: now)
        )

        let nocturne = PracticePiece(
            title: "Nocturne Op. 9 No. 2",
            artistOrComposer: "Chopin",
            instrument: .piano,
            startingBPM: 68,
            currentBPM: 82,
            targetBPM: 88,
            lyricsOrNotes: "Left hand legato — keep bass notes soft\nRubato breath on bar 12 trill",
            createdAt: pianoStart,
            lastPracticedAt: calendar.date(byAdding: .day, value: -2, to: now)
        )

        context.insert(neon)
        context.insert(vienna)
        context.insert(nocturne)

        // Realistic 6-week consistency heatmap pattern
        let offsetsAndMinutes: [(Int, Double, Double, PracticePiece, Int, StudioCaptureMode, Double?)] = [
            (0, 34, 40, neon, 102, .timelapse, 0.91),
            (1, 26, 31, vienna, 66, .sing, 0.88),
            (2, 42, 49, nocturne, 82, .timelapse, nil),
            (3, 19, 23, neon, 98, .cleanTake, 0.86),
            (4, 28, 33, vienna, 64, .sing, 0.85),
            (5, 16, 21, neon, 96, .timelapse, 0.84),
            (7, 38, 44, nocturne, 80, .timelapse, nil),
            (8, 22, 27, neon, 92, .timelapse, 0.82),
            (9, 31, 37, vienna, 62, .sing, 0.81),
            (11, 45, 52, nocturne, 78, .timelapse, nil),
            (12, 24, 29, neon, 88, .cleanTake, 0.79),
            (14, 18, 23, nocturne, 76, .timelapse, nil),
            (15, 35, 42, neon, 84, .timelapse, 0.77),
            (18, 20, 26, neon, 76, .cleanTake, 0.72),
            (21, 50, 58, nocturne, 74, .timelapse, nil),
            (22, 29, 35, nocturne, 72, .timelapse, nil),
            (25, 18, 24, nocturne, 70, .timelapse, nil),
            (28, 32, 39, nocturne, 68, .cleanTake, nil),
            (33, 21, 28, nocturne, 68, .timelapse, nil),
            (37, 36, 43, nocturne, 68, .timelapse, nil),
            (41, 15, 20, nocturne, 68, .timelapse, nil),
            (46, 40, 48, nocturne, 68, .timelapse, nil),
            (51, 24, 30, nocturne, 68, .timelapse, nil),
        ]

        for entry in offsetsAndMinutes {
            if let date = calendar.date(byAdding: .day, value: -entry.0, to: now) {
                let s = PracticeSession(
                    startedAt: date,
                    totalSeconds: entry.2 * 60,
                    activeSeconds: entry.1 * 60,
                    bpm: entry.4,
                    mode: entry.5,
                    avgIntonationAccuracy: entry.6,
                    piece: entry.3
                )
                context.insert(s)
            }
        }

        // Synthesize two playable Day 1 & Day 19 takes so the 9:16 Split Reel Exporter works out of the box
        if case let .cleanTake(day1Path, _)? = await StudioCameraEngine.synthesizeSimulatorClip(
            isTimelapse: false,
            pieceTitle: neon.title,
            dayNumber: 1,
            bpm: 76,
            reportedDuration: 18
        ) {
            let take1 = PracticeTake(
                recordedAt: guitarStart,
                dayNumber: 1,
                bpm: 76,
                durationSeconds: 18,
                videoRelativePath: day1Path,
                isCleanTake: true,
                wasClapTriggered: false,
                piece: neon
            )
            context.insert(take1)
            take1.thumbnailRelativePath = await GhostFrameStore.extractThumbnail(from: take1.videoURL, takeID: take1.id)
            neon.ghostFrameRelativePath = await GhostFrameStore.extractAndSaveGhost(from: take1.videoURL, pieceID: neon.id)
        }

        if case let .cleanTake(day19Path, _)? = await StudioCameraEngine.synthesizeSimulatorClip(
            isTimelapse: false,
            pieceTitle: neon.title,
            dayNumber: 19,
            bpm: 102,
            reportedDuration: 22
        ) {
            let take2 = PracticeTake(
                recordedAt: now,
                dayNumber: 19,
                bpm: 102,
                durationSeconds: 22,
                videoRelativePath: day19Path,
                isCleanTake: true,
                wasClapTriggered: true,
                piece: neon
            )
            context.insert(take2)
            take2.thumbnailRelativePath = await GhostFrameStore.extractThumbnail(from: take2.videoURL, takeID: take2.id)
        }

        try? context.save()
    }
}
