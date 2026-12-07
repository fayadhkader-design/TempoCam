import SwiftUI

struct GroupsView: View {
    @Environment(CloudKitGroupService.self) private var groupService

    @State private var showingCreateSheet = false
    @State private var showingJoinSheet = false

    var body: some View {
        NavigationStack {
            List {
                if groupService.groups.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                            Image(systemName: "person.2")
                                .font(.title2.weight(.light))
                                .foregroundStyle(TempoTheme.textSecondary)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Practice with friends")
                                    .font(TempoType.sectionTitle)
                                    .foregroundStyle(TempoTheme.textPrimary)

                                Text("Start a private group or join with a 6-character code to share short practice timelapses and see who showed up today.")
                                    .font(TempoType.secondary)
                                    .foregroundStyle(TempoTheme.textSecondary)
                                    .lineSpacing(2)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    HapticsManager.tap()
                                    showingCreateSheet = true
                                } label: {
                                    Text("Create Group")
                                        .font(TempoType.rowTitle.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 46)
                                        .background(
                                            RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                                .fill(TempoTheme.accent)
                                        )
                                }
                                .buttonStyle(.plain)

                                Button {
                                    HapticsManager.tap()
                                    showingJoinSheet = true
                                } label: {
                                    Text("Join Code")
                                        .font(TempoType.rowTitle)
                                        .foregroundStyle(TempoTheme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 46)
                                        .background(
                                            RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                                .fill(TempoTheme.surfaceElevated)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.top, 4)
                        }
                        .padding(.vertical, 8)
                        .listRowBackground(TempoTheme.surface)
                    }
                } else {
                    Section {
                        ForEach(groupService.groups) { group in
                            NavigationLink {
                                GroupDetailView(group: group)
                            } label: {
                                GroupListRow(
                                    group: group,
                                    members: groupService.membersByGroup[group.id] ?? [],
                                    postCount: (groupService.postsByGroup[group.id] ?? []).count
                                )
                            }
                            .listRowBackground(TempoTheme.surface)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    Task { await groupService.leaveGroup(groupID: group.id) }
                                } label: {
                                    Label("Leave", systemImage: "rectangle.portrait.and.arrow.right")
                                }
                            }
                        }
                    } footer: {
                        Text("Groups are private to people with your invite code.")
                    }

                    Section {
                        Button("Create another group") {
                            HapticsManager.tap()
                            showingCreateSheet = true
                        }
                        .foregroundStyle(TempoTheme.textPrimary)
                        .listRowBackground(TempoTheme.surface)

                        Button("Join with invite code") {
                            HapticsManager.tap()
                            showingJoinSheet = true
                        }
                        .foregroundStyle(TempoTheme.accent)
                        .listRowBackground(TempoTheme.surface)
                    }
                }

                if let err = groupService.errorMessage {
                    Section {
                        Text(err)
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.textSecondary)
                            .listRowBackground(TempoTheme.surface)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(TempoTheme.canvas)
            .navigationTitle("Groups")
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await groupService.refreshGroups()
            }
            .task {
                await groupService.refreshGroups()
                for group in groupService.groups {
                    await groupService.refreshGroupDetail(groupID: group.id)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingCreateSheet = true
                        } label: {
                            Label("Create Group", systemImage: "plus")
                        }
                        Button {
                            showingJoinSheet = true
                        } label: {
                            Label("Join with Code", systemImage: "person.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Add or join group")
                }
            }
            .sheet(isPresented: $showingCreateSheet) {
                CreateGroupSheet()
            }
            .sheet(isPresented: $showingJoinSheet) {
                JoinGroupSheet()
            }
        }
    }
}

private struct GroupListRow: View {
    let group: PracticeGroupDTO
    let members: [GroupMemberDTO]
    let postCount: Int

    private var activeTodayCount: Int {
        members.filter { $0.practicedToday() }.count
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(group.name)
                    .font(TempoType.rowTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if !members.isEmpty {
                        Text("\(activeTodayCount) of \(members.count) practiced today")
                    } else {
                        Text("Code \(group.formattedCode)")
                    }
                    if postCount > 0 {
                        Text("·")
                        Text("\(postCount) \(postCount == 1 ? "clip" : "clips")")
                    }
                }
                .font(TempoType.caption.monospacedDigit())
                .foregroundStyle(TempoTheme.textSecondary)
            }

            Spacer()

            if activeTodayCount > 0 {
                Circle()
                    .fill(TempoTheme.inTune)
                    .frame(width: 8, height: 8)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct CreateGroupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CloudKitGroupService.self) private var groupService

    @State private var groupName = ""
    @State private var memberName = ""
    @State private var isSubmitting = false
    @State private var errorText: String?

    private var canSubmit: Bool {
        !groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !memberName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Group") {
                    TextField("Group name (e.g. Guitar Crew)", text: $groupName)
                        .font(TempoType.body)
                    TextField("Your name", text: $memberName)
                        .font(TempoType.body)
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.accent)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TempoTheme.canvas)
            .navigationTitle("New Group")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if memberName.isEmpty {
                    memberName = groupService.displayName
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSubmitting ? "Creating…" : "Create") {
                        Task { await create() }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSubmit)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func create() async {
        isSubmitting = true
        errorText = nil
        defer { isSubmitting = false }
        do {
            _ = try await groupService.createGroup(name: groupName, authorName: memberName)
            HapticsManager.clapMarked()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct JoinGroupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CloudKitGroupService.self) private var groupService

    @State private var inviteCode = ""
    @State private var memberName = ""
    @State private var isSubmitting = false
    @State private var errorText: String?

    private var canSubmit: Bool {
        GroupInviteCode.isValid(inviteCode)
            && !memberName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // Clean native SF Pro input (never monospace)
                    TextField("6-character code", text: $inviteCode)
                        .font(TempoType.body)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()

                    TextField("Your name", text: $memberName)
                        .font(TempoType.body)
                } footer: {
                    Text("Ask a friend in your group for their 6-character code.")
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.accent)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TempoTheme.canvas)
            .navigationTitle("Join Group")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if memberName.isEmpty {
                    memberName = groupService.displayName
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSubmitting ? "Joining…" : "Join") {
                        Task { await join() }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSubmit)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func join() async {
        isSubmitting = true
        errorText = nil
        defer { isSubmitting = false }
        do {
            _ = try await groupService.joinGroup(inviteCode: inviteCode, authorName: memberName)
            HapticsManager.clapMarked()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
