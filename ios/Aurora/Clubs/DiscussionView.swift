import SwiftUI

/// A club book's discussion, spoiler-safe: the database only returns comments up to where
/// the reader is (or everything once finished or with the shield off). Matches the
/// website's /clubs/[id]/books/[clubBookId].
struct DiscussionView: View {
    let api: AuroraAPI
    let clubId: UUID
    let clubBookId: UUID
    @Environment(NotificationsModel.self) private var notificationsModel: NotificationsModel?
    @Environment(ShelfModel.self) private var shelf
    @State private var discussion: Discussion?
    @State private var isAdmin = false
    @State private var me: UUID?
    @State private var filterProfanity = true
    @State private var loaded = false
    @State private var error: String?
    @State private var composing: ComposeTarget?
    @State private var editing: DiscussionComment?
    @State private var reporting: DiscussionComment?
    @State private var backdrop: UIImage?
    @State private var choosingCover = false
    @State private var clubName = ""
    /// The log sheet, opened straight from here: logging unlocks more of the discussion.
    @State private var logging: ShelfEntry?

    struct ComposeTarget: Identifiable {
        let parent: DiscussionComment?
        let floor: Double
        var id: String { parent?.id.uuidString ?? "root" }
    }

    var body: some View {
        ScrollView {
            if let discussion {
                content(discussion)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 100)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            } else if loaded {
                ContentUnavailableView("Discussion not found", systemImage: "bubble.left.and.bubble.right", description: Text("The book may have been removed from the club."))
                    .padding(.top, 60)
            } else {
                ProgressView().padding(.top, 80)
            }
        }
        .background(AmbientBackground(cover: backdrop))
        .scrollContentBackground(.hidden)
        .navigationTitle("Discussion")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            if discussion != nil {
                Button { composing = ComposeTarget(parent: nil, floor: 0) } label: {
                    Label("Add a comment", systemImage: "square.and.pencil")
                }
                .buttonStyle(.pill)
                .padding(.bottom, 10)
            }
        }
        .task { await load() }
        .task { notificationsModel?.seen(clubBook: clubBookId) }
        .refreshable { await load() }
        .sheet(item: $composing) { target in
            if let discussion {
                CommentComposer(
                    api: api,
                    clubBookId: clubBookId,
                    bookId: discussion.clubBook.bookId,
                    viewerPercent: discussion.summary.viewerPercent,
                    parent: target.parent,
                    floor: target.floor
                ) { await load() }
            }
        }
        .sheet(isPresented: $choosingCover) {
            if let discussion {
                CoverPickerSheet(
                    api: api,
                    bookId: discussion.clubBook.bookId,
                    title: discussion.clubBook.book.title,
                    club: (clubBookId, clubName, discussion.clubBook.book.coverUrl)
                ) {
                    await load()
                    if let url = self.discussion?.clubBook.book.coverURL { backdrop = await CoverLoader.image(for: url) }
                }
            }
        }
        .sheet(item: $editing) { comment in
            EditCommentSheet(api: api, comment: comment) { await load() }
        }
        .sheet(item: $reporting) { comment in
            ReportSheet(api: api, subject: .comment, subjectId: comment.id, title: "Report comment")
        }
        .sheet(item: $logging) { entry in
            LogProgressSheet(api: api, entry: entry) {
                await shelf.refresh()
                await load()
            }
        }
        .errorAlert($error)
    }

    private func content(_ d: Discussion) -> some View {
        let threads = CommentThread.build(d.comments)
        let locked = DiscussionCopy.locked(count: Int(d.summary.lockedCount), next: d.summary.nextLockedPercent)
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 6) {
                    BookCoverView(title: d.clubBook.book.title, author: d.clubBook.book.authors.first, url: d.clubBook.book.coverURL, width: 72)
                    if isAdmin {
                        Button("Club cover art") { choosingCover = true }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.inkMuted)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Overline("Discussion")
                    Text(d.clubBook.book.title).font(Theme.display(26)).foregroundStyle(Theme.ink).lineLimit(3)
                    Text(d.clubBook.book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
            }

            // Where the reader is, and what that unlocks.
            VStack(alignment: .leading, spacing: 12) {
                if let mine = d.myShelf {
                    Text(positionText(mine, viewerPercent: d.summary.viewerPercent)).font(.subheadline).foregroundStyle(Theme.ink)
                    AuroraProgressBar(fraction: d.summary.viewerPercent / 100, height: 6)
                    if let entry = shelf.entry(id: mine.id) {
                        Button("Log progress") { logging = entry }
                            .buttonStyle(.smallPill)
                    }
                } else {
                    Text("Log where you are to see discussion up to that point. Until then you only see comments about the start.")
                        .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    Button("Start reading") {
                        act {
                            try await api.shelve(bookId: d.clubBook.bookId)
                            await shelf.refresh()
                        }
                    }
                    .buttonStyle(.smallPill(selected: true))
                }
                if let locked {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "lock.fill").font(.caption)
                        Text(locked).font(.footnote)
                        Spacer(minLength: 0)
                        if let mine = d.myShelf, mine.spoilerShield {
                            Button("Show everything") { act { try await api.setSpoilerShield(shelfEntryId: mine.id, on: false) } }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .foregroundStyle(Theme.inkMuted)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceSunken))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()

            if threads.isEmpty {
                EmptyNote(locked == nil ? "No comments yet" : "Nothing you can see yet",
                          detail: locked == nil ? "Start the conversation. Your comment is tagged with where you are, so nobody behind you sees spoilers." : "Comments further along unlock as you read.")
                    .glassPanel()
            }
            ForEach(threads) { thread in
                VStack(alignment: .leading, spacing: 14) {
                    CommentRow(
                        comment: thread.comment,
                        note: thread.orphan ? "Reply to a comment you can't see" : nil,
                        mine: thread.comment.authorId == me,
                        isAdmin: isAdmin,
                        filter: filterProfanity,
                        onReply: { composing = ComposeTarget(parent: thread.comment, floor: thread.comment.anchorPercent) },
                        onEdit: { editing = thread.comment },
                        onModerate: { op in act { try await api.moderateComment(thread.comment.id, op: op) } },
                        onReport: { reporting = thread.comment }
                    )
                    if !thread.replies.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(thread.replies) { reply in
                                CommentRow(
                                    comment: reply,
                                    note: nil,
                                    mine: reply.authorId == me,
                                    isAdmin: isAdmin,
                                    filter: filterProfanity,
                                    onReply: { composing = ComposeTarget(parent: reply, floor: max(thread.comment.anchorPercent, reply.anchorPercent)) },
                                    onEdit: { editing = reply },
                                    onModerate: { op in act { try await api.moderateComment(reply.id, op: op) } },
                                    onReport: { reporting = reply }
                                )
                            }
                        }
                        .padding(.leading, 18)
                        .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 2) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel(padding: 16)
            }
        }
    }

    private func positionText(_ mine: MyShelfPosition, viewerPercent: Double) -> String {
        if mine.status == "finished" { return "You've finished, so everything is visible." }
        if !mine.spoilerShield { return "Spoiler shield is off: you see everything." }
        return "Showing discussion up to \(Int(viewerPercent.rounded(.down)))%, where you are."
    }

    private func load() async {
        do {
            me = try? await api.currentUserId()
            discussion = try await api.discussion(clubBookId: clubBookId)
            if let club = try? await api.club(clubId) {
                isAdmin = club.myRole.isAdmin
                clubName = club.name
            }
            if let profile = try? await api.editableProfile() { filterProfanity = profile.filterProfanity }
            if backdrop == nil, let url = discussion?.clubBook.book.coverURL { backdrop = await CoverLoader.image(for: url) }
        } catch {
            if !loaded { self.error = "Couldn't load the discussion. Pull to try again." }
        }
        loaded = true
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

private struct CommentRow: View {
    let comment: DiscussionComment
    let note: String?
    let mine: Bool
    let isAdmin: Bool
    let filter: Bool
    var onReply: () -> Void
    var onEdit: () -> Void
    var onModerate: (String) -> Void
    var onReport: () -> Void

    var body: some View {
        if comment.deletedAt != nil {
            Text("Comment deleted.").font(.footnote).italic().foregroundStyle(Theme.inkFaint)
        } else {
            HStack(alignment: .top, spacing: 12) {
                AvatarImage(url: comment.author?.avatarUrl, name: comment.authorName)
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if let username = comment.author?.username {
                            NavigationLink(value: PersonRoute(username: username)) {
                                Text(comment.authorName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(comment.authorName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        }
                        TagBadge(text: DiscussionCopy.anchor(comment.anchorPercent, label: comment.anchorLabel), accent: comment.anchorPercent > 0)
                        Spacer(minLength: 0)
                        Menu {
                            Button("Reply", systemImage: "arrowshape.turn.up.left") { onReply() }
                            if mine {
                                Button("Edit", systemImage: "pencil") { onEdit() }
                                Button("Delete", systemImage: "trash", role: .destructive) { onModerate("delete") }
                            } else {
                                if isAdmin {
                                    Button(comment.hiddenAt == nil ? "Hide" : "Unhide", systemImage: comment.hiddenAt == nil ? "eye.slash" : "eye") {
                                        onModerate(comment.hiddenAt == nil ? "hide" : "unhide")
                                    }
                                }
                                Button("Report", systemImage: "flag") { onReport() }
                            }
                        } label: {
                            Image(systemName: "ellipsis").foregroundStyle(Theme.inkFaint).frame(width: 28, height: 22)
                        }
                        .accessibilityLabel("Comment options")
                    }
                    HStack(spacing: 6) {
                        Text(Timestamp.dayTime(comment.createdAt) + (comment.editedAt != nil ? " · edited" : ""))
                        if comment.hiddenAt != nil { TagBadge(text: "Hidden by an admin") }
                    }
                    .font(.caption2)
                    .foregroundStyle(Theme.inkFaint)
                    if let note { Text(note).font(.caption).foregroundStyle(Theme.inkFaint) }
                    Text(mine ? comment.body : DiscussionCopy.display(comment.body, filter: filter))
                        .font(.callout)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Button("Reply", action: onReply)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.inkMuted)
                }
            }
        }
    }
}

/// New comment or reply. The spoiler level defaults to where the writer is; they can
/// lower it to talk about earlier parts, but readers behind it won't see the comment.
private struct CommentComposer: View {
    let api: AuroraAPI
    let clubBookId: UUID
    let bookId: UUID
    let viewerPercent: Double
    let parent: DiscussionComment?
    let floor: Double
    var onPosted: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var anchor: Double = 0
    @State private var chapter = ""
    @State private var chapters: [Chapters.Chapter] = []
    @State private var posting = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let parent {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Replying to \(parent.authorName)").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                            Text(parent.body).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(3)
                        }
                    }
                    TextField(parent == nil ? "What did you think so far?" : "Write a reply…", text: $text, axis: .vertical)
                        .lineLimit(4 ... 12)
                        .focused($focused)
                        .glassField()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Spoilers up to").font(.subheadline).foregroundStyle(Theme.inkMuted)
                            Spacer()
                            Text(DiscussionCopy.anchor(anchor, label: nil)).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                        }
                        Slider(value: $anchor, in: minAnchor ... 100, step: 1).tint(Theme.accent)
                        if anchor > viewerPercent && viewerPercent < 100 {
                            Text("That's past where you are, so you're tagging it for readers further along.")
                                .font(.caption).foregroundStyle(Theme.accent)
                        }
                    }
                    .glassPanel(padding: 16)
                    if parent == nil {
                        if chapters.isEmpty {
                            TextField("Chapter (optional)", text: $chapter).glassField()
                        } else {
                            Menu {
                                Button("None") { chapter = "" }
                                ForEach(chapters.filter { $0.startPercent <= viewerPercent }) { c in
                                    Button(c.title) {
                                        chapter = c.title
                                        // Visible once readers reach the end of that chapter. Rounded up, never early.
                                        anchor = max(minAnchor, min(100, c.endPercent.rounded(.up)))
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(chapter.isEmpty ? "About a chapter (optional)" : chapter).foregroundStyle(chapter.isEmpty ? Theme.inkFaint : Theme.ink)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.inkFaint)
                                }
                                .glassField()
                            }
                        }
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
                }
                .padding(20)
            }
            .background(AmbientBackground())
            .navigationTitle(parent == nil ? "New comment" : "Reply")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(posting ? "Posting…" : parent == nil ? "Post" : "Reply") { post() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || posting)
                }
            }
            .onAppear {
                anchor = max(minAnchor, viewerPercent.rounded(.down))
                focused = true
            }
            .task {
                if parent == nil, let lists = try? await api.chapterLists(bookId: bookId).lists { chapters = Chapters.merge(lists) }
            }
        }
    }

    private var minAnchor: Double { min(100, floor.rounded(.up)) }

    private func post() {
        posting = true
        error = nil
        Task {
            do {
                try await api.postComment(clubBookId: clubBookId, parentId: parent?.id, body: text, anchorPercent: anchor, anchorLabel: parent == nil ? chapter : nil)
                await onPosted()
                dismiss()
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't post that."
            }
            posting = false
        }
    }
}

private struct EditCommentSheet: View {
    let api: AuroraAPI
    let comment: DiscussionComment
    var onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var saving = false
    @State private var error: String?

    init(api: AuroraAPI, comment: DiscussionComment, onSaved: @escaping () async -> Void) {
        self.api = api
        self.comment = comment
        self.onSaved = onSaved
        _text = State(initialValue: comment.body)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Comment", text: $text, axis: .vertical).lineLimit(4 ... 14).glassField()
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
                }
                .padding(20)
            }
            .background(AmbientBackground())
            .navigationTitle("Edit comment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saving = true
                        Task {
                            do {
                                try await api.editComment(comment.id, body: text)
                                await onSaved()
                                dismiss()
                            } catch {
                                self.error = "Couldn't save that edit."
                            }
                            saving = false
                        }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || saving)
                }
            }
        }
    }
}
