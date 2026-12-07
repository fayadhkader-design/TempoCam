import Foundation

enum GroupInviteCode {
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    /// Generates an unambiguous 6-character uppercase invite code (no 0/O/1/I).
    static func generate() -> String {
        String((0..<6).map { _ in alphabet.randomElement()! })
    }

    /// Normalizes user-entered codes by stripping spaces/hyphens and uppercasing.
    static func normalize(_ raw: String) -> String {
        let allowed = Set(alphabet)
        return raw
            .uppercased()
            .filter { allowed.contains($0) }
    }

    static func isValid(_ raw: String) -> Bool {
        normalize(raw).count == 6
    }

    /// Formats a 6-character code cleanly as `ABC 123` for display.
    static func formatted(_ raw: String) -> String {
        let clean = normalize(raw)
        guard clean.count == 6 else { return raw.uppercased() }
        let idx = clean.index(clean.startIndex, offsetBy: 3)
        return "\(clean[..<idx]) \(clean[idx...])"
    }
}

struct PracticeGroupDTO: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let inviteCode: String
    let createdBy: String
    let createdAt: Date

    var formattedCode: String {
        GroupInviteCode.formatted(inviteCode)
    }
}

struct GroupMemberDTO: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let groupID: String
    let memberID: String
    let displayName: String
    let lastPracticedDay: String // yyyy-MM-dd
    let todayMinutes: Int
    let streakDays: Int
    let joinedAt: Date

    func practicedToday(referenceDate: Date = .now) -> Bool {
        lastPracticedDay == Self.dayStamp(for: referenceDate)
    }

    var initials: String {
        let parts = displayName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }
        if letters.isEmpty { return "?" }
        return String(letters).uppercased()
    }

    static func dayStamp(for date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func nextStreak(
        currentStreak: Int,
        lastPracticedDay: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Int {
        let today = dayStamp(for: referenceDate)
        if lastPracticedDay == today {
            return max(1, currentStreak)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: referenceDate),
           lastPracticedDay == dayStamp(for: yesterday) {
            return max(1, currentStreak + 1)
        }
        return 1
    }
}

struct GroupPostDTO: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let groupID: String
    let memberID: String
    let authorName: String
    let pieceTitle: String
    let dayNumber: Int
    let activeSeconds: TimeInterval
    let modeRaw: String
    let note: String
    var kudosCount: Int
    let createdAt: Date
    var cachedVideoPath: String?
    var cachedThumbnailPath: String?

    var mode: StudioCaptureMode {
        StudioCaptureMode(rawValue: modeRaw) ?? .timelapse
    }

    var modeBadgeText: String {
        switch mode {
        case .timelapse: return "Timelapse"
        case .cleanTake: return "Clip"
        case .sing: return "Sing"
        }
    }

    var videoURL: URL? {
        guard let cachedVideoPath, !cachedVideoPath.isEmpty else { return nil }
        let url = URL(fileURLWithPath: cachedVideoPath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var thumbnailURL: URL? {
        guard let cachedThumbnailPath, !cachedThumbnailPath.isEmpty else { return nil }
        let url = URL(fileURLWithPath: cachedThumbnailPath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
