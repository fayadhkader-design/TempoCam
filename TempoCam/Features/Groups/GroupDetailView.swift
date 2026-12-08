import AVKit
import SwiftUI

struct GroupDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CloudKitGroupService.self) private var groupService
    let group: PracticeGroupDTO

    @State private var copiedCode = false
    @State private var playingPost: GroupPostDTO?
    @State private var showingLeaveConfirm = false
    @State private var postPendingDelete: GroupPostDTO?

    private var members: [GroupMemberDTO] {
        groupService.membersByGroup[group.id] ?? []
    }

    private var posts: [GroupPostDTO] {
        groupService.postsByGroup[group.id] ?? []
    }

    private var inviteShareMessage: String {
        "Join my TempoCam practice group \"\(group.name)\" with code \(group.formattedCode)"
    }

    var body: some View {
        List {
            // Latent-style Today's Practice Check-In Strip
            Section {
                VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                    if members.isEmpty {
                        Text("Invite friends with your code below to see who practiced today.")
                            .font(TempoType.secondary)
                            .foregroundStyle(TempoTheme.textSecondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {
                                ForEach(members) { member in
                                    MemberCheckInAvatar(member: member)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Divider()

                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = group.inviteCode
                            HapticsManager.clapMarked()
                            copiedCode = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_800_000_000)
                                copiedCode = false
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(copiedCode ? "Copied" : "Code \(group.formattedCode)")
                                    .font(TempoType.caption.weight(.semibold).monospacedDigit())
                                Image(systemName: copiedCode ? "checkmark" : "doc.on.doc")
                                    .font(.caption2)
                            }
                            .foregroundStyle(TempoTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(TempoTheme.surfaceElevated))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        ShareLink(item: inviteShareMessage) {
                            Label("Invite", systemImage: "square.and.arrow.up")
                                .font(TempoType.caption.weight(.semibold))
                                .foregroundStyle(TempoTheme.accent)
                        }
                    }
                }
                .padding(.vertical, 4)
                .listRowBackground(TempoTheme.surface)
            } header: {
                Text("Today")
                    .font(TempoType.sectionTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                    .textCase(nil)
            }

            // Vlogit-style Private Practice Roll
            Section {
                if posts.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No clips shared yet")
                            .font(TempoType.rowTitle)
                            .foregroundStyle(TempoTheme.textPrimary)
                        Text("After finishing a Timelapse or Clip in Practice, choose \"\(group.name)\" to share it privately here.")
                            .font(TempoType.secondary)
                            .foregroundStyle(TempoTheme.textSecondary)
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(TempoTheme.surface)
                } else {
                    ForEach(posts) { post in
                        let canDelete = groupService.isOwnPost(post)
                        GroupPostCard(
                            post: post,
                            hasGivenKudos: groupService.hasGivenKudos(to: post.id),
                            isOwnPost: canDelete,
                            onPlay: {
                                playingPost = post
                            },
                            onKudos: {
                                Task { await groupService.sendKudos(postID: post.id, groupID: group.id) }
                            },
                            onDelete: canDelete ? {
                                postPendingDelete = post
                            } : nil
                        )
                        .listRowBackground(TempoTheme.surface)
                    }
                }
            } header: {
                Text("Recent Practice")
                    .font(TempoType.sectionTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                    .textCase(nil)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(TempoTheme.canvas)
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        UIPasteboard.general.string = group.inviteCode
                        HapticsManager.clapMarked()
                        copiedCode = true
                    } label: {
                        Label("Copy Invite Code", systemImage: "doc.on.doc")
                    }

                    Button(role: .destructive) {
                        showingLeaveConfirm = true
                    } label: {
                        Label("Leave Group", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Group options")
            }
        }
        .confirmationDialog(
            "Leave \"\(group.name)\"?",
            isPresented: $showingLeaveConfirm,
            titleVisibility: .visible
        ) {
            Button("Leave Group", role: .destructive) {
                Task {
                    await groupService.leaveGroup(groupID: group.id)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can rejoin anytime with code \(group.formattedCode).")
        }
        .confirmationDialog(
            "Delete this clip from \"\(group.name)\"?",
            isPresented: Binding(
                get: { postPendingDelete != nil },
                set: { if !$0 { postPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Clip", role: .destructive) {
                if let target = postPendingDelete {
                    postPendingDelete = nil
                    Task { await groupService.deletePost(postID: target.id, groupID: group.id) }
                }
            }
            Button("Cancel", role: .cancel) { postPendingDelete = nil }
        } message: {
            Text("Your original recording stays saved locally in Practice.")
        }
        .refreshable {
            await groupService.refreshGroupDetail(groupID: group.id)
        }
        .task {
            await groupService.refreshGroupDetail(groupID: group.id)
        }
        .sheet(item: $playingPost) { post in
            GroupPostPlayerSheet(post: post)
        }
    }
}

private struct MemberCheckInAvatar: View {
    let member: GroupMemberDTO

    private var didPracticeToday: Bool {
        member.practicedToday()
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(TempoTheme.surfaceElevated)
                    .frame(width: 50, height: 50)

                Circle()
                    .stroke(
                        didPracticeToday ? TempoTheme.inTune : TempoTheme.divider,
                        lineWidth: didPracticeToday ? 2.5 : 1.0
                    )
                    .frame(width: 56, height: 56)

                Text(member.initials)
                    .font(TempoType.rowTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
            }

            VStack(spacing: 1) {
                Text(member.displayName.split(separator: " ").first.map(String.init) ?? member.displayName)
                    .font(TempoType.caption.weight(.medium))
                    .foregroundStyle(TempoTheme.textPrimary)
                    .lineLimit(1)

                Text(didPracticeToday ? "\(member.todayMinutes)m · \(member.streakDays)d" : "\(member.streakDays)d")
                    .font(TempoType.micro.monospacedDigit())
                    .foregroundStyle(didPracticeToday ? TempoTheme.inTune : TempoTheme.textTertiary)
            }
        }
        .frame(width: 68)
    }
}

private struct GroupPostCard: View {
    let post: GroupPostDTO
    let hasGivenKudos: Bool
    let isOwnPost: Bool
    let onPlay: () -> Void
    let onKudos: () -> Void
    let onDelete: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(post.authorName)
                    .font(TempoType.rowTitle)
                    .foregroundStyle(TempoTheme.textPrimary)

                Spacer()

                Text(post.createdAt.formatted(.relative(presentation: .named)))
                    .font(TempoType.caption)
                    .foregroundStyle(TempoTheme.textTertiary)
            }

            // Clean video preview card
            Button(action: onPlay) {
                ZStack {
                    TempoTheme.viewfinderBlack

                    if let img = GhostFrameStore.loadImage(at: post.thumbnailURL) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color(red: 0.08, green: 0.08, blue: 0.095)
                    }

                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.74)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(TempoTheme.viewfinderInk.opacity(0.92))

                    VStack {
                        HStack {
                            Text("\(post.modeBadgeText) · Day \(post.dayNumber)")
                                .font(TempoType.micro.monospacedDigit())
                                .foregroundStyle(TempoTheme.viewfinderInk)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.black.opacity(0.58)))
                            Spacer()
                        }
                        Spacer()
                        HStack {
                            Text(post.pieceTitle)
                                .font(TempoType.rowTitle)
                                .foregroundStyle(TempoTheme.viewfinderInk)
                                .lineLimit(1)
                            Spacer()
                            Text(PracticeStatsCalculator.formatDurationShort(post.activeSeconds))
                                .font(TempoType.caption.monospacedDigit())
                                .foregroundStyle(TempoTheme.viewfinderMuted)
                        }
                    }
                    .padding(12)
                }
                .frame(height: 196)
                .clipShape(RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous))
            }
            .buttonStyle(.plain)

            if !post.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(post.note)
                    .font(TempoType.secondary)
                    .foregroundStyle(TempoTheme.textSecondary)
            }

            HStack {
                Button(action: onKudos) {
                    HStack(spacing: 6) {
                        Image(systemName: hasGivenKudos ? "hands.clap.fill" : "hands.clap")
                            .font(.subheadline)
                            .foregroundStyle(hasGivenKudos ? TempoTheme.accent : TempoTheme.textSecondary)
                        Text(post.kudosCount > 0 ? "\(post.kudosCount)" : "Kudos")
                            .font(TempoType.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(hasGivenKudos ? TempoTheme.accent : TempoTheme.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(TempoTheme.surfaceElevated))
                }
                .buttonStyle(.plain)

                Spacer()

                if isOwnPost, let onDelete {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(TempoTheme.textTertiary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete clip")
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct GroupPostPlayerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let post: GroupPostDTO

    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            ZStack {
                TempoTheme.viewfinderBlack.ignoresSafeArea()

                if let url = post.videoURL {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                        .onAppear {
                            let av = AVPlayer(url: url)
                            player = av
                            av.play()
                        }
                        .onDisappear {
                            player?.pause()
                        }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "video")
                            .font(.largeTitle)
                            .foregroundStyle(TempoTheme.viewfinderMuted)
                        Text("Loading clip…")
                            .font(TempoType.rowTitle)
                            .foregroundStyle(TempoTheme.viewfinderInk)
                    }
                }
            }
            .navigationTitle("\(post.authorName) · \(post.pieceTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
