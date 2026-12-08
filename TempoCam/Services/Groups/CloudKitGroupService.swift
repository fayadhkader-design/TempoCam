import CloudKit
import Foundation
import Observation

enum GroupServiceError: LocalizedError {
    case invalidInviteCode
    case groupNotFound
    case emptyName
    case iCloudUnavailable
    case cloudError(String)

    var errorDescription: String? {
        switch self {
        case .invalidInviteCode:
            return "Enter a valid 6-character group code."
        case .groupNotFound:
            return "No group matches that code. Double-check with your friend."
        case .emptyName:
            return "Enter a name to continue."
        case .iCloudUnavailable:
            return "Sign in to iCloud in iPhone Settings to sync with friend groups."
        case .cloudError(let detail):
            return detail
        }
    }
}

@MainActor
@Observable
final class CloudKitGroupService {
    private(set) var groups: [PracticeGroupDTO] = []
    private(set) var membersByGroup: [String: [GroupMemberDTO]] = [:]
    private(set) var postsByGroup: [String: [GroupPostDTO]] = [:]
    private(set) var isLoading = false
    private(set) var isUsingLocalPreview = false
    var errorMessage: String?

    var displayName: String {
        didSet {
            UserDefaults.standard.set(displayName, forKey: Self.displayNameKey)
        }
    }

    let memberID: String

    private static let memberIDKey = "tempocam.groups.memberID"
    private static let displayNameKey = "tempocam.groups.displayName"
    private static let cachedGroupsKey = "tempocam.groups.cached"
    private static let localKudosKey = "tempocam.groups.kudosGiven"

    private var givenKudosPostIDs: Set<String> = []

    private enum RecordType {
        static let group = "PracticeGroup"
        static let member = "GroupMember"
        static let post = "GroupPost"
    }

    private var container: CKContainer {
        CKContainer(identifier: AppConstants.cloudKitContainerID)
    }

    private var publicDB: CKDatabase {
        container.publicCloudDatabase
    }

    private static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("GroupMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    init() {
        if let savedID = UserDefaults.standard.string(forKey: Self.memberIDKey), !savedID.isEmpty {
            self.memberID = savedID
        } else {
            let newID = UUID().uuidString
            UserDefaults.standard.set(newID, forKey: Self.memberIDKey)
            self.memberID = newID
        }
        self.displayName = UserDefaults.standard.string(forKey: Self.displayNameKey) ?? ""
        self.givenKudosPostIDs = Set(UserDefaults.standard.stringArray(forKey: Self.localKudosKey) ?? [])
        loadCachedGroups()
    }

    func hasGivenKudos(to postID: String) -> Bool {
        givenKudosPostIDs.contains(postID)
    }

    func isOwnPost(_ post: GroupPostDTO) -> Bool {
        post.memberID == memberID
    }

    // MARK: - Group Lifecycle

    func refreshGroups() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        guard await isICloudAvailable() else {
            isUsingLocalPreview = true
            return
        }
        isUsingLocalPreview = false

        do {
            let memberPred = NSPredicate(format: "memberID == %@", memberID)
            let memberQuery = CKQuery(recordType: RecordType.member, predicate: memberPred)
            let (memberMatches, _) = try await publicDB.records(matching: memberQuery, resultsLimit: 30)

            var groupIDs: [String] = []
            for (_, result) in memberMatches {
                if case .success(let record) = result,
                   let gid = record["groupID"] as? String {
                    groupIDs.append(gid)
                }
            }

            if groupIDs.isEmpty {
                groups = []
                persistCachedGroups()
                return
            }

            var fetched: [PracticeGroupDTO] = []
            for gid in Set(groupIDs) {
                let recordID = CKRecord.ID(recordName: gid)
                if let record = try? await publicDB.record(for: recordID),
                   let dto = Self.parseGroup(record) {
                    fetched.append(dto)
                }
            }

            groups = fetched.sorted { $0.createdAt > $1.createdAt }
            persistCachedGroups()
        } catch {
            errorMessage = Self.friendlyError(error)
        }
    }

    func createGroup(name: String, authorName: String) async throws -> PracticeGroupDTO {
        let cleanGroup = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAuthor = authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanGroup.isEmpty, !cleanAuthor.isEmpty else {
            throw GroupServiceError.emptyName
        }
        displayName = cleanAuthor

        let code = GroupInviteCode.generate()
        let groupID = UUID().uuidString
        let now = Date.now

        guard await isICloudAvailable() else {
            // Local preview fallback when iCloud is unavailable (e.g., Simulator)
            isUsingLocalPreview = true
            let localGroup = PracticeGroupDTO(
                id: groupID,
                name: cleanGroup,
                inviteCode: code,
                createdBy: memberID,
                createdAt: now
            )
            let selfMember = GroupMemberDTO(
                id: "\(groupID)_\(memberID)",
                groupID: groupID,
                memberID: memberID,
                displayName: cleanAuthor,
                lastPracticedDay: "",
                todayMinutes: 0,
                streakDays: 0,
                joinedAt: now
            )
            groups.insert(localGroup, at: 0)
            membersByGroup[groupID] = [selfMember]
            postsByGroup[groupID] = []
            persistCachedGroups()
            return localGroup
        }

        let groupRecord = CKRecord(recordType: RecordType.group, recordID: CKRecord.ID(recordName: groupID))
        groupRecord["name"] = cleanGroup as CKRecordValue
        groupRecord["inviteCode"] = code as CKRecordValue
        groupRecord["createdBy"] = memberID as CKRecordValue
        groupRecord["createdAt"] = now as CKRecordValue

        let memberRecordID = CKRecord.ID(recordName: "\(groupID)_\(memberID)")
        let memberRecord = CKRecord(recordType: RecordType.member, recordID: memberRecordID)
        memberRecord["groupID"] = groupID as CKRecordValue
        memberRecord["memberID"] = memberID as CKRecordValue
        memberRecord["displayName"] = cleanAuthor as CKRecordValue
        memberRecord["lastPracticedDay"] = "" as CKRecordValue
        memberRecord["todayMinutes"] = Int64(0) as CKRecordValue
        memberRecord["streakDays"] = Int64(0) as CKRecordValue
        memberRecord["joinedAt"] = now as CKRecordValue

        do {
            _ = try await publicDB.save(groupRecord)
            _ = try await publicDB.save(memberRecord)
            let dto = PracticeGroupDTO(id: groupID, name: cleanGroup, inviteCode: code, createdBy: memberID, createdAt: now)
            groups.insert(dto, at: 0)
            persistCachedGroups()
            await refreshGroupDetail(groupID: groupID)
            return dto
        } catch {
            throw GroupServiceError.cloudError(Self.friendlyError(error))
        }
    }

    func joinGroup(inviteCode: String, authorName: String) async throws -> PracticeGroupDTO {
        let code = GroupInviteCode.normalize(inviteCode)
        let cleanAuthor = authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count == 6 else { throw GroupServiceError.invalidInviteCode }
        guard !cleanAuthor.isEmpty else { throw GroupServiceError.emptyName }
        displayName = cleanAuthor

        guard await isICloudAvailable() else {
            throw GroupServiceError.iCloudUnavailable
        }

        do {
            let pred = NSPredicate(format: "inviteCode == %@", code)
            let query = CKQuery(recordType: RecordType.group, predicate: pred)
            let (matches, _) = try await publicDB.records(matching: query, resultsLimit: 1)

            guard let first = matches.first,
                  case .success(let groupRecord) = first.1,
                  let dto = Self.parseGroup(groupRecord) else {
                throw GroupServiceError.groupNotFound
            }

            let now = Date.now
            let memberRecordID = CKRecord.ID(recordName: "\(dto.id)_\(memberID)")
            let memberRecord = CKRecord(recordType: RecordType.member, recordID: memberRecordID)
            memberRecord["groupID"] = dto.id as CKRecordValue
            memberRecord["memberID"] = memberID as CKRecordValue
            memberRecord["displayName"] = cleanAuthor as CKRecordValue
            memberRecord["lastPracticedDay"] = "" as CKRecordValue
            memberRecord["todayMinutes"] = Int64(0) as CKRecordValue
            memberRecord["streakDays"] = Int64(0) as CKRecordValue
            memberRecord["joinedAt"] = now as CKRecordValue

            _ = try? await publicDB.save(memberRecord)

            if !groups.contains(where: { $0.id == dto.id }) {
                groups.insert(dto, at: 0)
                persistCachedGroups()
            }
            await refreshGroupDetail(groupID: dto.id)
            return dto
        } catch let err as GroupServiceError {
            throw err
        } catch {
            throw GroupServiceError.cloudError(Self.friendlyError(error))
        }
    }

    func leaveGroup(groupID: String) async {
        groups.removeAll { $0.id == groupID }
        membersByGroup[groupID] = nil
        postsByGroup[groupID] = nil
        persistCachedGroups()

        guard await isICloudAvailable() else { return }
        let memberRecordID = CKRecord.ID(recordName: "\(groupID)_\(memberID)")
        _ = try? await publicDB.deleteRecord(withID: memberRecordID)
    }

    func deletePost(postID: String, groupID: String) async {
        guard let existing = postsByGroup[groupID]?.first(where: { $0.id == postID }),
              isOwnPost(existing) else { return }

        postsByGroup[groupID]?.removeAll { $0.id == postID }
        if let videoPath = existing.cachedVideoPath, videoPath.contains("GroupMedia") {
            try? FileManager.default.removeItem(atPath: videoPath)
        }
        if let thumbPath = existing.cachedThumbnailPath, thumbPath.contains("GroupMedia") {
            try? FileManager.default.removeItem(atPath: thumbPath)
        }

        guard await isICloudAvailable() else { return }
        let recordID = CKRecord.ID(recordName: postID)
        _ = try? await publicDB.deleteRecord(withID: recordID)
    }

    func refreshGroupDetail(groupID: String) async {
        guard await isICloudAvailable() else { return }

        do {
            let pred = NSPredicate(format: "groupID == %@", groupID)

            // Fetch members
            let memberQuery = CKQuery(recordType: RecordType.member, predicate: pred)
            let (memberMatches, _) = try await publicDB.records(matching: memberQuery, resultsLimit: 50)
            var members: [GroupMemberDTO] = []
            for (_, result) in memberMatches {
                if case .success(let rec) = result, let m = Self.parseMember(rec) {
                    members.append(m)
                }
            }
            members.sort { lhs, rhs in
                if lhs.practicedToday() != rhs.practicedToday() {
                    return lhs.practicedToday()
                }
                return lhs.streakDays > rhs.streakDays
            }
            membersByGroup[groupID] = members

            // Fetch shared group posts (newest first)
            let postQuery = CKQuery(recordType: RecordType.post, predicate: pred)
            postQuery.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
            let (postMatches, _) = try await publicDB.records(matching: postQuery, resultsLimit: 30)
            var posts: [GroupPostDTO] = []
            for (_, result) in postMatches {
                if case .success(let rec) = result, let p = Self.parsePost(rec) {
                    posts.append(p)
                }
            }
            postsByGroup[groupID] = posts
        } catch {
            errorMessage = Self.friendlyError(error)
        }
    }

    func postSessionToGroup(
        groupID: String,
        pieceTitle: String,
        dayNumber: Int,
        activeSeconds: TimeInterval,
        mode: StudioCaptureMode,
        videoURL: URL?,
        note: String
    ) async throws {
        let author = displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Musician" : displayName
        let postID = UUID().uuidString
        let now = Date.now
        let mins = max(1, Int((activeSeconds / 60.0).rounded()))

        // Generate thumbnail locally if video exists
        var localThumbURL: URL?
        if let videoURL, FileManager.default.fileExists(atPath: videoURL.path) {
            if let thumbRel = await GhostFrameStore.extractThumbnail(from: videoURL, takeID: UUID()) {
                localThumbURL = AppConstants.Storage.takesDirectory.appendingPathComponent(thumbRel)
            }
        }

        if !(await isICloudAvailable()) {
            let localPost = GroupPostDTO(
                id: postID,
                groupID: groupID,
                memberID: memberID,
                authorName: author,
                pieceTitle: pieceTitle,
                dayNumber: dayNumber,
                activeSeconds: activeSeconds,
                modeRaw: mode.rawValue,
                note: note,
                kudosCount: 0,
                createdAt: now,
                cachedVideoPath: videoURL?.path,
                cachedThumbnailPath: localThumbURL?.path
            )
            var list = postsByGroup[groupID] ?? []
            list.insert(localPost, at: 0)
            postsByGroup[groupID] = list

            // Update local check-in strip
            var members = membersByGroup[groupID] ?? []
            if let idx = members.firstIndex(where: { $0.memberID == memberID }) {
                let existing = members[idx]
                let nextStreak = GroupMemberDTO.nextStreak(
                    currentStreak: existing.streakDays,
                    lastPracticedDay: existing.lastPracticedDay,
                    referenceDate: now
                )
                let todayStamp = GroupMemberDTO.dayStamp(for: now)
                let updatedMins = existing.lastPracticedDay == todayStamp ? existing.todayMinutes + mins : mins
                members[idx] = GroupMemberDTO(
                    id: existing.id,
                    groupID: groupID,
                    memberID: memberID,
                    displayName: author,
                    lastPracticedDay: todayStamp,
                    todayMinutes: updatedMins,
                    streakDays: nextStreak,
                    joinedAt: existing.joinedAt
                )
                membersByGroup[groupID] = members
            }
            return
        }

        let postRecord = CKRecord(recordType: RecordType.post, recordID: CKRecord.ID(recordName: postID))
        postRecord["groupID"] = groupID as CKRecordValue
        postRecord["memberID"] = memberID as CKRecordValue
        postRecord["authorName"] = author as CKRecordValue
        postRecord["pieceTitle"] = pieceTitle as CKRecordValue
        postRecord["dayNumber"] = Int64(dayNumber) as CKRecordValue
        postRecord["activeSeconds"] = activeSeconds as CKRecordValue
        postRecord["modeRaw"] = mode.rawValue as CKRecordValue
        postRecord["note"] = note as CKRecordValue
        postRecord["kudosCount"] = Int64(0) as CKRecordValue
        postRecord["createdAt"] = now as CKRecordValue

        var tempUploadURL: URL?
        if let videoURL, FileManager.default.fileExists(atPath: videoURL.path) {
            let prepared = await GroupVideoCompressor.compressForUpload(sourceURL: videoURL)
            postRecord["videoAsset"] = CKAsset(fileURL: prepared.uploadURL)
            if prepared.isTemporaryFile {
                tempUploadURL = prepared.uploadURL
            }
        }
        if let localThumbURL, FileManager.default.fileExists(atPath: localThumbURL.path) {
            postRecord["thumbnailAsset"] = CKAsset(fileURL: localThumbURL)
        }

        defer {
            if let tempUploadURL {
                try? FileManager.default.removeItem(at: tempUploadURL)
            }
        }

        do {
            _ = try await publicDB.save(postRecord)
            await updateMemberCheckIn(groupID: groupID, authorName: author, addedMinutes: mins, date: now)
            await refreshGroupDetail(groupID: groupID)
        } catch {
            throw GroupServiceError.cloudError(Self.friendlyError(error))
        }
    }

    func sendKudos(postID: String, groupID: String) async {
        guard !givenKudosPostIDs.contains(postID) else { return }
        givenKudosPostIDs.insert(postID)
        UserDefaults.standard.set(Array(givenKudosPostIDs), forKey: Self.localKudosKey)
        HapticsManager.tap()

        if var list = postsByGroup[groupID], let idx = list.firstIndex(where: { $0.id == postID }) {
            list[idx].kudosCount += 1
            postsByGroup[groupID] = list
        }

        guard await isICloudAvailable() else { return }
        let recordID = CKRecord.ID(recordName: postID)
        if let record = try? await publicDB.record(for: recordID) {
            let current = (record["kudosCount"] as? Int64) ?? 0
            record["kudosCount"] = (current + 1) as CKRecordValue
            _ = try? await publicDB.save(record)
        }
    }

    /// Loads a realistic private friend-group preview locally when testing on Simulator or without iCloud.
    func seedSampleLocalGroup() async {
        isUsingLocalPreview = true
        let gid = "sample-guitar-crew"
        let now = Date.now
        let today = GroupMemberDTO.dayStamp(for: now)
        let yesterday = GroupMemberDTO.dayStamp(for: Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now)

        let group = PracticeGroupDTO(
            id: gid,
            name: "UNC Guitar Crew",
            inviteCode: "G7K4M9",
            createdBy: memberID,
            createdAt: Calendar.current.date(byAdding: .day, value: -14, to: now) ?? now
        )

        let meName = displayName.isEmpty ? "Fayadh" : displayName
        let members: [GroupMemberDTO] = [
            GroupMemberDTO(id: "\(gid)_\(memberID)", groupID: gid, memberID: memberID, displayName: meName, lastPracticedDay: today, todayMinutes: 28, streakDays: 6, joinedAt: now),
            GroupMemberDTO(id: "\(gid)_m2", groupID: gid, memberID: "m2", displayName: "Maya Chen", lastPracticedDay: today, todayMinutes: 42, streakDays: 11, joinedAt: now),
            GroupMemberDTO(id: "\(gid)_m3", groupID: gid, memberID: "m3", displayName: "Devon Brooks", lastPracticedDay: today, todayMinutes: 19, streakDays: 4, joinedAt: now),
            GroupMemberDTO(id: "\(gid)_m4", groupID: gid, memberID: "m4", displayName: "Samir Patel", lastPracticedDay: yesterday, todayMinutes: 0, streakDays: 3, joinedAt: now),
        ]

        var clipPath: String?
        var thumbPath: String?
        if case let .cleanTake(rel, _)? = await StudioCameraEngine.synthesizeSimulatorClip(
            isTimelapse: false,
            pieceTitle: "Blackbird",
            dayNumber: 12,
            bpm: 94,
            reportedDuration: 18
        ) {
            let url = AppConstants.Storage.takesDirectory.appendingPathComponent(rel)
            clipPath = url.path
            if let tRel = await GhostFrameStore.extractThumbnail(from: url, takeID: UUID()) {
                thumbPath = AppConstants.Storage.takesDirectory.appendingPathComponent(tRel).path
            }
        }

        let posts: [GroupPostDTO] = [
            GroupPostDTO(
                id: "sample-post-1",
                groupID: gid,
                memberID: "m2",
                authorName: "Maya Chen",
                pieceTitle: "Blackbird — Fingerpicking",
                dayNumber: 12,
                activeSeconds: 2520,
                modeRaw: StudioCaptureMode.timelapse.rawValue,
                note: "Finally nailed the bridge transition without pausing",
                kudosCount: 3,
                createdAt: Calendar.current.date(byAdding: .minute, value: -35, to: now) ?? now,
                cachedVideoPath: clipPath,
                cachedThumbnailPath: thumbPath
            ),
            GroupPostDTO(
                id: "sample-post-2",
                groupID: gid,
                memberID: "m3",
                authorName: "Devon Brooks",
                pieceTitle: "Vienna — Chorus Vocal Run",
                dayNumber: 7,
                activeSeconds: 1140,
                modeRaw: StudioCaptureMode.sing.rawValue,
                note: "Stayed in tune on the high note this time",
                kudosCount: 2,
                createdAt: Calendar.current.date(byAdding: .hour, value: -3, to: now) ?? now,
                cachedVideoPath: clipPath,
                cachedThumbnailPath: thumbPath
            ),
        ]

        if !groups.contains(where: { $0.id == gid }) {
            groups.insert(group, at: 0)
        }
        membersByGroup[gid] = members
        postsByGroup[gid] = posts
        persistCachedGroups()
    }

    // MARK: - Private Helpers

    private func updateMemberCheckIn(groupID: String, authorName: String, addedMinutes: Int, date: Date) async {
        let memberRecordID = CKRecord.ID(recordName: "\(groupID)_\(memberID)")
        let today = GroupMemberDTO.dayStamp(for: date)

        let record: CKRecord
        if let existing = try? await publicDB.record(for: memberRecordID) {
            record = existing
            let prevDay = (existing["lastPracticedDay"] as? String) ?? ""
            let prevMins = Int((existing["todayMinutes"] as? Int64) ?? 0)
            let prevStreak = Int((existing["streakDays"] as? Int64) ?? 0)
            let nextStreak = GroupMemberDTO.nextStreak(currentStreak: prevStreak, lastPracticedDay: prevDay, referenceDate: date)
            let nextMins = prevDay == today ? prevMins + addedMinutes : addedMinutes

            record["displayName"] = authorName as CKRecordValue
            record["lastPracticedDay"] = today as CKRecordValue
            record["todayMinutes"] = Int64(nextMins) as CKRecordValue
            record["streakDays"] = Int64(nextStreak) as CKRecordValue
        } else {
            record = CKRecord(recordType: RecordType.member, recordID: memberRecordID)
            record["groupID"] = groupID as CKRecordValue
            record["memberID"] = memberID as CKRecordValue
            record["displayName"] = authorName as CKRecordValue
            record["lastPracticedDay"] = today as CKRecordValue
            record["todayMinutes"] = Int64(addedMinutes) as CKRecordValue
            record["streakDays"] = Int64(1) as CKRecordValue
            record["joinedAt"] = date as CKRecordValue
        }
        _ = try? await publicDB.save(record)
    }

    private func isICloudAvailable() async -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        do {
            let status = try await container.accountStatus()
            return status == .available
        } catch {
            return false
        }
        #endif
    }

    private func loadCachedGroups() {
        guard let data = UserDefaults.standard.data(forKey: Self.cachedGroupsKey),
              let decoded = try? JSONDecoder().decode([PracticeGroupDTO].self, from: data) else { return }
        groups = decoded
    }

    private func persistCachedGroups() {
        if let data = try? JSONEncoder().encode(groups) {
            UserDefaults.standard.set(data, forKey: Self.cachedGroupsKey)
        }
    }

    private static func parseGroup(_ record: CKRecord) -> PracticeGroupDTO? {
        guard let name = record["name"] as? String,
              let code = record["inviteCode"] as? String else { return nil }
        return PracticeGroupDTO(
            id: record.recordID.recordName,
            name: name,
            inviteCode: code,
            createdBy: (record["createdBy"] as? String) ?? "",
            createdAt: (record["createdAt"] as? Date) ?? (record.creationDate ?? .now)
        )
    }

    private static func parseMember(_ record: CKRecord) -> GroupMemberDTO? {
        guard let gid = record["groupID"] as? String,
              let mid = record["memberID"] as? String,
              let name = record["displayName"] as? String else { return nil }
        return GroupMemberDTO(
            id: record.recordID.recordName,
            groupID: gid,
            memberID: mid,
            displayName: name,
            lastPracticedDay: (record["lastPracticedDay"] as? String) ?? "",
            todayMinutes: Int((record["todayMinutes"] as? Int64) ?? 0),
            streakDays: Int((record["streakDays"] as? Int64) ?? 0),
            joinedAt: (record["joinedAt"] as? Date) ?? (record.creationDate ?? .now)
        )
    }

    private static func parsePost(_ record: CKRecord) -> GroupPostDTO? {
        guard let gid = record["groupID"] as? String,
              let author = record["authorName"] as? String,
              let title = record["pieceTitle"] as? String else { return nil }

        let pid = record.recordID.recordName
        var videoPath: String?
        if let asset = record["videoAsset"] as? CKAsset, let src = asset.fileURL {
            let dst = cacheDirectory.appendingPathComponent("post-\(pid).mp4")
            if !FileManager.default.fileExists(atPath: dst.path) {
                try? FileManager.default.copyItem(at: src, to: dst)
            }
            if FileManager.default.fileExists(atPath: dst.path) {
                videoPath = dst.path
            }
        }

        var thumbPath: String?
        if let asset = record["thumbnailAsset"] as? CKAsset, let src = asset.fileURL {
            let dst = cacheDirectory.appendingPathComponent("thumb-\(pid).jpg")
            if !FileManager.default.fileExists(atPath: dst.path) {
                try? FileManager.default.copyItem(at: src, to: dst)
            }
            if FileManager.default.fileExists(atPath: dst.path) {
                thumbPath = dst.path
            }
        }

        return GroupPostDTO(
            id: pid,
            groupID: gid,
            memberID: (record["memberID"] as? String) ?? "",
            authorName: author,
            pieceTitle: title,
            dayNumber: Int((record["dayNumber"] as? Int64) ?? 1),
            activeSeconds: (record["activeSeconds"] as? Double) ?? 60,
            modeRaw: (record["modeRaw"] as? String) ?? StudioCaptureMode.timelapse.rawValue,
            note: (record["note"] as? String) ?? "",
            kudosCount: Int((record["kudosCount"] as? Int64) ?? 0),
            createdAt: (record["createdAt"] as? Date) ?? (record.creationDate ?? .now),
            cachedVideoPath: videoPath,
            cachedThumbnailPath: thumbPath
        )
    }

    private static func friendlyError(_ error: Error) -> String {
        if let ck = error as? CKError {
            switch ck.code {
            case .notAuthenticated:
                return "Sign in to iCloud in iPhone Settings to sync with friend groups."
            case .networkUnavailable, .networkFailure:
                return "No internet connection. Try again when back online."
            default:
                return "iCloud sync paused. Pull to refresh in a moment."
            }
        }
        return error.localizedDescription
    }
}
