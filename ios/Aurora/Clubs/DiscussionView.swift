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
    /// The club's ratings of a finished book, as a picture to share.
    @State private var picture: ShareCard.Request?
    /// The book's chapters, when it has a list: comments are tagged by chapter instead of percent.
    @State private var chapters: [Chapters.Chapter] = []

    struct ComposeTarget: Identifiable {
        let parent: DiscussionComment?
        let floor: Double
        var id: String { parent?.id.uuidString ?? "root" }
    }

    var body: some View {
        screenBody
            .usageScreen("Club discussion")
    }

    @ViewBuilder private var screenBody: some View {
        ScrollView {
            if let discussion {
                content(discussion)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 100)
                    // Centred when flat; in one pane when the Duo is half open like a book.
                    .readableColumn(720)
            } else if loaded {
                ContentUnavailableView("Discussion not found", systemImage: "bubble.left.and.bubble.right", description: Text("The book may have been removed from the club.").foregroundStyle(Theme.secondaryText))
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .ambientBackground(cover: backdrop)
        .scrollContentBackground(.hidden)
        .navigationTitle("Discussion")
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .bottomActionBar {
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
                    chapters: chapters,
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
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
        .sheet(item: $logging) { entry in
            LogProgressSheet(api: api, entry: entry, via: .club) {
                await shelf.refresh()
                await load()
            }
        }
        .errorAlert($error)
    }

    private func content(_ d: Discussion) -> some View {
        let threads = CommentThread.build(d.comments)
        let locked = DiscussionCopy.locked(count: Int(d.summary.lockedCount), next: d.summary.nextLockedPercent)
        let unlocked = DiscussionCopy.unlocked(d.comments, news: d.news, me: me)
        return VStack(alignment: .leading, spacing: 20) {
            if !clubName.isEmpty { ClubNameLink(clubId: clubId, name: clubName) }
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 6) {
                    BookCoverLink(bookId: d.clubBook.bookId, book: d.clubBook.book, width: 72)
                    if isAdmin {
                        Button("Club cover art") { choosingCover = true }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.inkMuted)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    BookTitleLink(bookId: d.clubBook.bookId, title: d.clubBook.book.title, size: 26)
                    AuthorLinks(authors: d.clubBook.book.authors)
                }
            }

            if d.clubBook.status == "finished" {
                Button {
                    picture = ShareCard.Request(.clubFinish(clubBookId: clubBookId, bookId: d.clubBook.bookId, clubName: clubName))
                } label: {
                    Label(ClubFinish.label, systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.smallPill)
            }

            // Where the reader is, and what that unlocks.
            VStack(alignment: .leading, spacing: 12) {
                if let mine = d.myShelf {
                    Text(positionText(mine, viewerPercent: d.summary.viewerPercent)).font(.subheadline).foregroundStyle(Theme.ink)
                    AuroraProgressBar(fraction: d.summary.viewerPercent / 100, height: 6)
                    if let unlocked {
                        Text(unlocked).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                    if let entry = shelf.entry(id: mine.id) {
                        Button("Log progress") { logging = entry }
                            .buttonStyle(.smallPill)
                    }
                } else {
                    Text("Log where you are to see discussion up to that point. Until then you only see comments about the start.")
                        .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    Button("Start reading") {
                        act {
                            try await api.shelve(bookId: d.clubBook.bookId, via: .club)
                            await shelf.refresh()
                        }
                    }
                    .buttonStyle(.smallPill(selected: true))
                }
                if let locked {
                    // The message takes the full width; "Show everything" sits under it
                    // instead of squeezing it into a narrow column.
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "lock.fill").font(.caption)
                            Text(locked).font(.footnote)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let mine = d.myShelf, mine.spoilerShield {
                            Button("Show everything") { act { try await api.setSpoilerShield(shelfEntryId: mine.id, on: false) } }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(minHeight: 44)
                                .padding(.leading, 20)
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
                        isNew: DiscussionCopy.isNew(thread.comment, news: d.news, me: me),
                        tally: DiscussionCopy.tally(thread.comment.reactions ?? [], me: me),
                        isAdmin: isAdmin,
                        filter: filterProfanity,
                        onReact: { kind, on in react(thread.comment, kind: kind, on: on) },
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
                                    isNew: DiscussionCopy.isNew(reply, news: d.news, me: me),
                                    tally: DiscussionCopy.tally(reply.reactions ?? [], me: me),
                                    isAdmin: isAdmin,
                                    filter: filterProfanity,
                                    onReact: { kind, on in react(reply, kind: kind, on: on) },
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
                .glassPanel()
            }
        }
    }

    private func positionText(_ mine: MyShelfPosition, viewerPercent: Double) -> String {
        if mine.status == "finished" { return "You've finished, so everything is visible." }
        if !mine.spoilerShield { return "Spoiler shield is off: you see everything." }
        if let chapter = Chapters.chapter(at: viewerPercent, in: chapters.filter({ $0.startPercent <= viewerPercent })) {
            return "You're in \(chapter.title). Showing discussion up to where you are."
        }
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
            if chapters.isEmpty, let bookId = discussion?.clubBook.bookId, let lists = try? await api.chapterLists(bookId: bookId).lists {
                chapters = Chapters.merge(lists)
            }
            if backdrop == nil, let url = discussion?.clubBook.book.coverURL { backdrop = await CoverLoader.image(for: url) }
        } catch {
            if !loaded { self.error = "Couldn't load the discussion. Pull to try again." }
        }
        loaded = true
    }

    /// Shows the reaction at once, then saves it.
    private func react(_ comment: DiscussionComment, kind: String, on: Bool) {
        guard let me else { return }
        if var d = discussion, let i = d.comments.firstIndex(where: { $0.id == comment.id }) {
            var list = d.comments[i].reactions ?? []
            list.removeAll { $0.kind == kind && $0.userId == me }
            if on { list.append(DiscussionComment.Reaction(kind: kind, userId: me)) }
            d.comments[i].reactions = list
            Haptics.tap()
            Motion.run { discussion = d }
        }
        act { try await api.setReaction(commentId: comment.id, kind: kind, on: on) }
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
    /// Posted, or unlocked by your reading, since you were last here.
    let isNew: Bool
    let tally: [ReactionTally]
    let isAdmin: Bool
    let filter: Bool
    var onReact: (String, Bool) -> Void
    var onReply: () -> Void
    var onEdit: () -> Void
    var onModerate: (String) -> Void
    var onReport: () -> Void
    @State private var deleting = false

    /// What the ⋯ offers, and holding the comment too (as holding a book opens the book's menu).
    @ViewBuilder private var menuItems: some View {
        Button("Reply", systemImage: "arrowshape.turn.up.left") { onReply() }
        Button("Copy", systemImage: "doc.on.doc") {
            UIPasteboard.general.string = mine ? comment.body : DiscussionCopy.display(comment.body, filter: filter)
        }
        if mine {
            Button("Edit", systemImage: "pencil") { onEdit() }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
        } else {
            if isAdmin {
                Button(comment.hiddenAt == nil ? "Hide" : "Unhide", systemImage: comment.hiddenAt == nil ? "eye.slash" : "eye") {
                    onModerate(comment.hiddenAt == nil ? "hide" : "unhide")
                }
            }
            Button("Report", systemImage: "flag") { onReport() }
        }
    }

    var body: some View {
        if comment.deletedAt != nil {
            Text("Comment deleted.").font(.footnote).italic().foregroundStyle(Theme.inkFaint)
        } else {
            row.heldMenu { menuItems }
        }
    }

    private var row: some View {
        Group {
            HStack(alignment: .top, spacing: 12) {
                PersonLink(username: comment.author?.username, reach: 6) {
                    AvatarImage(url: comment.author?.avatarUrl, name: comment.authorName)
                        .frame(width: 32, height: 32)
                }
                // The name beside it says who, and opens the same profile.
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        PersonLink(username: comment.author?.username, reach: 13) {
                            Text(comment.authorName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        }
                        TagBadge(text: DiscussionCopy.chip(comment.anchorPercent, label: comment.anchorLabel), accent: comment.anchorPercent > 0)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if isNew {
                            Text("NEW").font(.caption2.weight(.bold)).tracking(1.2).foregroundStyle(Theme.accent)
                                .accessibilityLabel("New")
                        }
                        Menu {
                            menuItems
                        } label: {
                            Image(systemName: "ellipsis").foregroundStyle(Theme.inkFaint).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Comment options")
                        // A 44 pt tap area that takes up the room of the 28 x 22 pt mark it is drawn as.
                        .padding(.horizontal, -8)
                        .padding(.vertical, -11)
                        .asksFirst("Delete your comment?", isPresented: $deleting, confirm: "Delete", message: "Replies to it stay.") { onModerate("delete") }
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
                    FlowLayout(spacing: 8) {
                        ForEach(tally.filter { $0.count > 0 }) { t in
                            let label = DiscussionCopy.reactionLabels[t.kind] ?? t.kind
                            Button { onReact(t.kind, !t.mine) } label: {
                                Text("\(label) \(t.count)").font(.caption.weight(.semibold)).rollsNumber(t.count)
                            }
                            .buttonStyle(.smallPill(selected: t.mine))
                            .accessibilityLabel("\(label), \(t.count)")
                            .accessibilityAddTraits(t.mine ? .isSelected : [])
                        }
                        // The kinds nobody has picked yet, so the row stays short.
                        let rest = tally.filter { $0.count == 0 }
                        if !rest.isEmpty {
                            Menu {
                                ForEach(rest) { t in
                                    Button(DiscussionCopy.reactionLabels[t.kind] ?? t.kind, systemImage: DiscussionCopy.reactionSymbols[t.kind] ?? "heart") {
                                        onReact(t.kind, true)
                                    }
                                }
                            } label: {
                                Text("React").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                                    .padding(.vertical, 7).padding(.horizontal, 4).contentShape(Rectangle())
                            }
                        }
                        Button(action: onReply) {
                            Text("Reply").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                                .padding(.vertical, 7).padding(.horizontal, 4).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    // With no reaction pill in front, the row starts with a word, which has 4
                    // points of tap room on its left: give them back so it starts under the comment.
                    .padding(.leading, tally.contains { $0.count > 0 } ? 0 : -4)
                }
            }
        }
    }
}

/// New comment or reply. The spoiler level is a chapter when the book has a chapter list
/// ("Safe to read after Chapter 12"), starting on the chapter the writer is in; clubmates see
/// the comment once they finish it. Books without chapters fall back to a percent slider.
private struct CommentComposer: View {
    let api: AuroraAPI
    let clubBookId: UUID
    let bookId: UUID
    let viewerPercent: Double
    /// The book's chapters, if it has a list.
    let chapters: [Chapters.Chapter]
    let parent: DiscussionComment?
    let floor: Double
    var onPosted: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var anchor: Double = 0
    @State private var chapter = ""
    /// Which chapter choice is picked; nil until the sheet appears.
    @State private var choice: Int?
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
                    if let picked {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Safe to read after").font(.subheadline).foregroundStyle(Theme.inkMuted)
                            Menu {
                                ForEach(Array(choices.enumerated()), id: \.offset) { i, c in
                                    Button(c.title + (c.current ? " (where you are)" : "")) { choice = i }
                                }
                            } label: {
                                HStack {
                                    Text(picked.title + (picked.current ? " (where you are)" : ""))
                                        .foregroundStyle(Theme.ink).lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.inkFaint)
                                }
                                .glassField()
                            }
                            .accessibilityLabel("Safe to read after \(picked.title)")
                            Text("Clubmates see it once they finish that chapter.").font(.caption).foregroundStyle(Theme.inkMuted)
                        }
                        .glassPanel(padding: 16)
                    } else {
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
                            TextField("Chapter (optional)", text: $chapter).glassField()
                        }
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
                }
                .padding(20)
            }
            .ambientBackground()
            .navigationTitle(parent == nil ? "New comment" : "Reply")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(posting ? "Posting…" : parent == nil ? "Post" : "Reply") { post() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || posting)
                }
            }
            .onAppear {
                anchor = max(minAnchor, viewerPercent.rounded(.down))
                focused = true
            }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(text))
    }

    private var minAnchor: Double { min(100, floor.rounded(.up)) }

    private var options: (choices: [ChapterChoice], selected: Int) {
        DiscussionCopy.chapterChoices(chapters, viewerPercent: viewerPercent, floor: floor)
    }

    private var choices: [ChapterChoice] { options.choices }

    /// The chapter the comment is tagged with, when the book has chapters the writer has reached.
    private var picked: ChapterChoice? {
        let o = options
        guard !o.choices.isEmpty else { return nil }
        return o.choices[min(max(choice ?? o.selected, 0), o.choices.count - 1)]
    }

    private func post() {
        posting = true
        error = nil
        Task {
            do {
                // By chapter: visible once readers finish it. Otherwise the percent on the slider.
                let level = picked.map { max(minAnchor, $0.anchor) } ?? anchor
                let label = picked?.title ?? (parent == nil ? chapter : nil)
                try await api.postComment(clubBookId: clubBookId, parentId: parent?.id, body: text, anchorPercent: level, anchorLabel: label)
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
            .ambientBackground()
            .navigationTitle("Edit comment")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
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
        .sheetClose("Cancel", unsaved: TypedText.changed(text, from: comment.body))
    }
}
