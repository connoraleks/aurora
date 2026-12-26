import SwiftUI

// A spot in a club's book and what was said about it: the pieces the reader, the audiobook
// player and the discussion page share, the sheet that writes a comment and the one that opens
// a mark. Matches passage-card.tsx and composer.tsx on the website.

// MARK: - The words, the emoji, the comments

/// What a passage is about: its words, or the pages, the chapter or the audio place.
struct PassageHeading: View {
    let passage: Passage
    let totalPages: Int?
    var filterProfanity = true

    var body: some View {
        if let quote = passage.quote {
            PassageQuote(DiscussionCopy.display(quote, filter: filterProfanity))
        } else {
            Text(Passages.place(passage, totalPages: totalPages))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.inkMuted)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Words from the book, set the way a book would.
struct PassageQuote: View {
    let text: String
    var lines: Int?

    init(_ text: String, lines: Int? = nil) {
        self.text = text
        self.lines = lines
    }

    var body: some View {
        Text("\u{201C}\(text)\u{201D}")
            .font(Theme.display(17, weight: .regular).italic())
            .lineSpacing(3)
            .lineLimit(lines)
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The emoji people left on a passage, yours outlined, and a plus for another. `trailing` sits at
/// the end of the row.
struct PassageReactions<Trailing: View>: View {
    let reactions: [Passage.Tally]
    let onReact: (String, Bool) -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(reactions) { tally in
                if let reaction = PassageReaction.of(tally.kind) { pill(tally, reaction) }
            }
            ReactionPlus(mine: Set(reactions.filter(\.mine).map(\.kind)), onReact: onReact) {
                Image(systemName: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.surface))
                    .overlay(Circle().stroke(Theme.line))
                    .onCard()
                    .contentShape(Circle())
            }
            trailing()
        }
        .settles(on: reactions)
    }

    private func pill(_ tally: Passage.Tally, _ reaction: PassageReaction) -> some View {
        Button { onReact(tally.kind, !tally.mine) } label: {
            HStack(spacing: 6) {
                Text(reaction.emoji).font(.title3)
                Text("\(tally.count)").font(.subheadline.weight(.semibold)).monospacedDigit().rollsNumber(tally.count)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Capsule().fill(tally.mine ? Theme.accentSoft : Theme.surface))
            .overlay(Capsule().strokeBorder(tally.mine ? Theme.accent : Theme.line, lineWidth: tally.mine ? 1.5 : 1))
            .onCard()
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pops(on: tally.mine)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityLabel("\(reaction.label), \(tally.count)")
        .accessibilityAddTraits(tally.mine ? .isSelected : [])
    }
}

extension PassageReactions where Trailing == EmptyView {
    init(reactions: [Passage.Tally], onReact: @escaping (String, Bool) -> Void) {
        self.init(reactions: reactions, onReact: onReact, trailing: { EmptyView() })
    }
}

/// A button that opens every emoji there is to leave.
struct ReactionPlus<Label: View>: View {
    var mine: Set<String> = []
    let onReact: (String, Bool) -> Void
    @ViewBuilder var label: () -> Label
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: { label() }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a reaction")
            .popover(isPresented: $picking) {
                ReactionGrid(mine: mine) { kind, on in
                    picking = false
                    onReact(kind, on)
                }
                .presentationCompactAdaptation(.popover)
            }
    }
}

private struct ReactionGrid: View {
    let mine: Set<String>
    let onReact: (String, Bool) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 0), count: 6), spacing: 0) {
            ForEach(PassageReaction.all) { reaction in
                let on = mine.contains(reaction.kind)
                Button { onReact(reaction.kind, !on) } label: {
                    Text(reaction.emoji)
                        .font(.title2)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? Theme.accentSoft : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(reaction.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(width: 264)
        .padding(10)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// What a comment's ⋯ offers, and holding the comment too.
struct CommentMenuItems: View {
    let comment: DiscussionComment
    let mine: Bool
    let isAdmin: Bool
    let filter: Bool
    let onReply: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onModerate: (String) -> Void
    let onReport: () -> Void
    /// The word reactions, where there is no React button beside the comment.
    var tally: [ReactionTally] = []
    var onReact: (String, Bool) -> Void = { _, _ in }

    var body: some View {
        Button("Reply", systemImage: "arrowshape.turn.up.left", action: onReply)
        if !tally.isEmpty {
            Menu("React", systemImage: "face.smiling") {
                ForEach(tally) { t in
                    Toggle(DiscussionCopy.reactionLabels[t.kind] ?? t.kind, isOn: Binding(get: { t.mine }, set: { onReact(t.kind, $0) }))
                }
            }
        }
        Button("Copy", systemImage: "doc.on.doc") {
            UIPasteboard.general.string = mine ? comment.body : DiscussionCopy.display(comment.body, filter: filter)
        }
        if mine {
            Button("Edit", systemImage: "pencil", action: onEdit)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        } else {
            if isAdmin {
                Button(comment.hiddenAt == nil ? "Hide" : "Unhide", systemImage: comment.hiddenAt == nil ? "eye.slash" : "eye") {
                    onModerate(comment.hiddenAt == nil ? "hide" : "unhide")
                }
            }
            Button("Report", systemImage: "flag", action: onReport)
        }
    }
}

/// A comment under the passage it is about: who, one quiet detail (the chapter, or how long
/// ago), and the words. The ⋯ and a hold open its menu.
struct PassageCommentRow: View {
    let comment: DiscussionComment
    let detail: String?
    let mine: Bool
    var isNew = false
    /// Off in a sheet, which has nowhere to go.
    var linksPeople = false
    let isAdmin: Bool
    let filter: Bool
    let onReply: () -> Void
    let onEdit: () -> Void
    let onModerate: (String) -> Void
    let onReport: () -> Void
    /// What readers said back in a word ("Same 2"), on the discussion page.
    var tally: [ReactionTally] = []
    var onReact: (String, Bool) -> Void = { _, _ in }
    @State private var deleting = false

    private var menu: CommentMenuItems {
        CommentMenuItems(comment: comment, mine: mine, isAdmin: isAdmin, filter: filter, onReply: onReply, onEdit: onEdit,
                         onDelete: { deleting = true }, onModerate: onModerate, onReport: onReport, tally: tally, onReact: onReact)
    }

    private var username: String? { linksPeople ? comment.author?.username : nil }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PersonLink(username: username, reach: 6) {
                AvatarImage(url: comment.author?.avatarUrl, name: comment.authorName).frame(width: 32, height: 32)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    PersonLink(username: username, reach: 10) {
                        Text(comment.authorName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                    if let detail {
                        Text(detail + (comment.editedAt != nil ? " · edited" : ""))
                            .font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                    if isNew {
                        Text("NEW").font(.caption2.weight(.bold)).tracking(1.2).foregroundStyle(Theme.accent)
                            .accessibilityLabel("New")
                    }
                }
                if comment.hiddenAt != nil { TagBadge(text: "Hidden by an admin") }
                Text(mine ? comment.body : DiscussionCopy.display(comment.body, filter: filter))
                    .font(.callout)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if tally.contains(where: { $0.count > 0 }) {
                    FlowLayout(spacing: 8) { WordReactions(tally: tally, onReact: onReact) }.padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu { menu } label: {
                Image(systemName: "ellipsis").foregroundStyle(Theme.inkFaint).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Comment options")
            // A 44 pt tap area that takes up the room of the mark it is drawn as.
            .padding(.horizontal, -8)
            .padding(.vertical, -11)
            .asksFirst("Delete your comment?", isPresented: $deleting, confirm: "Delete", message: "Replies to it stay.") { onModerate("delete") }
        }
        .heldMenu { menu }
    }
}

/// The word reactions a comment got ("Love 2"), yours filled in.
struct WordReactions: View {
    let tally: [ReactionTally]
    let onReact: (String, Bool) -> Void

    var body: some View {
        ForEach(tally.filter { $0.count > 0 }) { t in
            let label = DiscussionCopy.reactionLabels[t.kind] ?? t.kind
            Button { onReact(t.kind, !t.mine) } label: {
                Text("\(label) \(t.count)").font(.caption.weight(.semibold)).rollsNumber(t.count)
            }
            .buttonStyle(.smallPill(selected: t.mine))
            .accessibilityLabel("\(label), \(t.count)")
            .accessibilityAddTraits(t.mine ? .isSelected : [])
        }
    }
}

/// When clubmates get to read what's being written.
struct OpensLine: View {
    let spot: PassageSpot

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "lock").font(.footnote)
            Text(Passages.opensText(spot)).font(.footnote).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.accent)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Writing one

/// A comment about to be written: what it can be about, the first picked.
struct PassageDraft: Identifiable {
    struct Scope: Identifiable, Equatable {
        /// "This sentence", "2 pages".
        let label: String
        /// Which ones, for a spot with no words to show ("Pages 2 to 3").
        var detail: String?
        let spot: PassageSpot
        var id: String { label }
    }

    let id = UUID()
    let title: String
    let scopes: [Scope]
    var picked = 0
}

/// "Add your thought": the words or the pages, a box to write in, how much of the book it is
/// about, which club gets it and when it opens for them.
struct PassageCommentSheet: View {
    let api: AuroraAPI
    let draft: PassageDraft
    let clubs: [BookClubRead]
    var onPosted: (BookClubRead, PassageSpot) -> Void = { _, _ in }
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ClubMarkPrefs.clubKey) private var lastClub = ""
    @State private var picked: Int
    @State private var text = ""
    @State private var posting = false
    @State private var error: FormError?
    @FocusState private var focused: Bool

    init(api: AuroraAPI, draft: PassageDraft, clubs: [BookClubRead], onPosted: @escaping (BookClubRead, PassageSpot) -> Void = { _, _ in }) {
        self.api = api
        self.draft = draft
        self.clubs = clubs
        self.onPosted = onPosted
        _picked = State(initialValue: draft.picked)
    }

    private var scope: PassageDraft.Scope { draft.scopes[min(picked, draft.scopes.count - 1)] }
    private var club: BookClubRead? { ClubMarkPrefs.pick(clubs, last: lastClub) }
    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The player asks how far back first: there are no words to show above the box.
    private var heard: Bool { scope.spot.kind == .audio || draft.scopes.contains { $0.spot.kind == .audio } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if heard {
                        pills
                    } else if let quote = scope.spot.quote {
                        PassageQuote(quote, lines: 6)
                    } else if let detail = scope.detail {
                        Text(detail).font(.subheadline.weight(.medium)).foregroundStyle(Theme.inkMuted)
                    }
                    TextField("What did you think?", text: $text, axis: .vertical)
                        .lineLimit(3 ... 10)
                        .focused($focused)
                        .glassField()
                    if !heard { pills }
                    to
                    OpensLine(spot: scope.spot)
                    FormErrorText(error)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settles(on: picked)
            }
            .ambientBackground()
            .showsFormError(error)
            .navigationTitle(draft.title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton(posting ? "Posting…" : "Post", action: post).disabled(words.isEmpty || posting || club == nil)
                }
            }
            .onAppear { focused = true }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(text))
        .presentationDetents([.medium, .large])
        .followsAppTheme()
    }

    private var pills: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(draft.scopes.enumerated()), id: \.element.id) { i, option in
                Button(option.label) {
                    Haptics.tap()
                    picked = i
                }
                .buttonStyle(.smallPill(selected: i == picked))
                .accessibilityHint(option.detail ?? "")
                .accessibilityAddTraits(i == picked ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What it's about")
    }

    @ViewBuilder private var to: some View {
        if let club {
            let name = Text("To ").foregroundStyle(Theme.inkMuted) + Text(club.club.name).foregroundStyle(Theme.ink).fontWeight(.semibold)
            if clubs.count > 1 {
                Menu {
                    Picker("Club", selection: Binding(get: { club.club.id.uuidString }, set: { lastClub = $0 })) {
                        ForEach(clubs) { Text($0.club.name).tag($0.club.id.uuidString) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        name.font(.subheadline).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .padding(.vertical, -10)
                .accessibilityLabel("To \(club.club.name). Change the club")
            } else {
                name.font(.subheadline)
            }
        }
    }

    private func post() {
        guard let club, !posting else { return }
        let spot = scope.spot
        posting = true
        error = nil
        Task {
            do {
                if spot.kind == .book {
                    try await api.postComment(clubBookId: club.id, parentId: nil, body: words, anchorPercent: spot.to, anchorLabel: spot.label)
                } else {
                    try await api.markPassage(clubBookId: club.id, spot: spot, comment: words)
                }
                lastClub = club.club.id.uuidString
                Haptics.success()
                onPosted(club, spot)
                dismiss()
            } catch {
                self.error = FormError((error as? SocialError)?.errorDescription ?? "Couldn't post that.")
            }
            posting = false
        }
    }
}

extension ClubMarkPrefs {
    /// The club a comment goes to: the last one written to when it's reading this book.
    static func pick(_ clubs: [BookClubRead], last: String?) -> BookClubRead? {
        clubs.first { $0.club.id.uuidString == last } ?? clubs.first
    }
}

/// The pill that says what a new comment is about, and changes it.
struct AboutMenu: View {
    let choices: [AboutChoice]
    let picked: AboutChoice
    let onPick: (AboutChoice) -> Void

    var body: some View {
        Menu {
            Picker("About", selection: Binding(get: { picked.key }, set: { key in
                if let choice = choices.first(where: { $0.key == key }) { onPick(choice) }
            })) {
                ForEach(choices) { Text($0.label).tag($0.key) }
            }
        } label: {
            Text(picked.label).modifier(SmallPillLook())
        }
        .accessibilityLabel("About \(picked.label)")
        .accessibilityHint("Changes what your comment is about")
    }
}

// MARK: - Opening a mark

/// A mark on the page or in the player, tapped: the words, the emoji, what clubmates said, and a
/// box to answer in.
struct PassageSheet: View {
    let api: AuroraAPI
    let club: BookClubRead
    let totalPages: Int?
    /// How far the page on screen goes, as `club_passages` was asked with.
    let reached: Double?
    /// The passage as it is after something here changed it; nil once nothing is left on it.
    var onChange: (UUID, Passage?) -> Void = { _, _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var passage: Passage
    @State private var comments: [DiscussionComment]?
    @State private var gone = false
    @State private var failed = false
    @State private var text = ""
    @State private var sending = false
    /// The comment whose menu said Reply, until it's sent or put away.
    @State private var replyingTo: UUID?
    @State private var editing: DiscussionComment?
    @State private var reporting: DiscussionComment?
    @State private var error: String?
    @State private var me: UUID?
    @State private var isAdmin = false
    @State private var filterProfanity = true
    @FocusState private var focused: Bool

    init(api: AuroraAPI, club: BookClubRead, passage: Passage, totalPages: Int?, reached: Double?, onChange: @escaping (UUID, Passage?) -> Void = { _, _ in }) {
        self.api = api
        self.club = club
        self.totalPages = totalPages
        self.reached = reached
        self.onChange = onChange
        _passage = State(initialValue: passage)
    }

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var shown: [DiscussionComment] { (comments ?? []).filter { $0.deletedAt == nil } }
    /// Nil too if it was deleted in the meantime.
    private var answered: DiscussionComment? { shown.first { $0.id == replyingTo } }

    private var title: String {
        let n = comments == nil ? passage.commentCount : shown.count
        if n > 0 { return n == 1 ? "1 comment" : "\(n) comments" }
        let r = passage.reactionCount
        return r == 0 ? club.club.name : r == 1 ? "1 reaction" : "\(r) reactions"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PassageHeading(passage: passage, totalPages: totalPages, filterProfanity: filterProfanity)
                    PassageReactions(reactions: passage.reactions, onReact: react)
                    if gone {
                        EmptyNote("This isn't here anymore", detail: "It was deleted, or it's further on than your saved place.")
                    } else if failed, comments == nil {
                        EmptyNote("Couldn't load the comments", detail: "Check your connection and try again.")
                        Button("Try again") { Task { await load() } }.buttonStyle(.smallPill)
                    } else if comments == nil, passage.commentCount > 0 {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 20)
                    }
                    ForEach(shown) { comment in
                        PassageCommentRow(
                            comment: comment,
                            detail: Timestamp.date(comment.createdAt).map { Passages.ago($0) },
                            mine: comment.authorId == me,
                            isAdmin: isAdmin,
                            filter: filterProfanity,
                            onReply: {
                                replyingTo = comment.id
                                focused = true
                            },
                            onEdit: { editing = comment },
                            onModerate: { op in act { try await api.moderateComment(comment.id, op: op) } },
                            onReport: { reporting = comment }
                        )
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .ambientBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .bottomActionBar { if !gone { replyBar } }
            .task { await load() }
            .task { await loadViewer() }
            .errorAlert($error)
            .sheet(item: $editing) { comment in
                EditCommentSheet(api: api, comment: comment) { await load() }.followsAppTheme()
            }
            .sheet(item: $reporting) { comment in
                ReportSheet(api: api, subject: .comment, subjectId: comment.id, title: "Report comment").followsAppTheme()
            }
        }
        .sheetClose(unsaved: TypedText.changed(text))
        .presentationDetents([.medium, .large])
        .followsAppTheme()
    }

    private var replyBar: some View {
        VStack(spacing: 8) {
            if let answered {
                WritingStrip(title: "Replying to \(answered.authorName)",
                             detail: answered.authorId == me ? answered.body : DiscussionCopy.display(answered.body, filter: filterProfanity),
                             clear: "Stop replying") { replyingTo = nil }
            }
            HStack(alignment: .bottom, spacing: 8) {
                WritingField(shown.isEmpty ? "Comment" : "Reply", text: $text, focused: $focused, onReturn: send)
                SendArrow(enabled: !words.isEmpty && !sending, action: send)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .settles(on: answered?.id)
    }

    private func load() async {
        do {
            guard let thread = try await api.passageThread(passage.id, reached: reached) else {
                onChange(passage.id, nil)
                // You took back the last thing on it: nothing left to show.
                if comments != nil { return dismiss() }
                gone = true
                comments = []
                return
            }
            gone = false
            failed = false
            passage = thread.passage
            comments = thread.comments
            onChange(passage.id, passage)
        } catch {
            failed = true
        }
    }

    private func loadViewer() async {
        me = try? await api.currentUserId()
        if let profile = try? await api.editableProfile() { filterProfanity = profile.filterProfanity }
        if let club = try? await api.club(club.club.id) { isAdmin = club.myRole.isAdmin }
    }

    private func react(_ kind: String, on: Bool) {
        Haptics.tap()
        passage = passage.reacting(kind, on: on)
        act { try await api.setPassageReaction(passage.id, kind: kind, on: on, reached: reached) }
    }

    private func send() {
        guard !words.isEmpty, !sending else { return }
        let body = words, parent = Passages.answered(picked: replyingTo, among: shown)
        sending = true
        Task {
            let sent = await performed($error) {
                try await api.postComment(clubBookId: club.id, parentId: parent, passageId: passage.id, body: body,
                                          anchorPercent: passage.anchorPercent, anchorLabel: passage.label)
            }
            // What was typed stays when it didn't go through.
            if sent {
                text = ""
                replyingTo = nil
                Haptics.success()
                await load()
            }
            sending = false
        }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

// MARK: - How marks show

/// The switches for clubmates' marks, on this device.
struct ClubMarksSheet: View {
    @AppStorage(ClubMarkPrefs.showKey) private var show = true
    @AppStorage(ClubMarkPrefs.reactionsKey) private var reactions = true
    @AppStorage(ClubMarkPrefs.waitKey) private var waitForChapter = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row("Show marks on the page", "Off, they stay in the discussion only.", isOn: $show)
                    row("Show reactions", "Off, only comments are marked.", isOn: $reactions).disabled(!show)
                    row("Wait for the end of the chapter", "Marks appear once you finish the chapter.", isOn: $waitForChapter).disabled(!show)
                }
            }
            .themedForm()
            .navigationTitle("Club marks")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Done")
        .presentationDetents([.medium, .large])
        .followsAppTheme()
    }

    private func row(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// A mark that was tapped, on the page or in the player.
struct OpenedMark: Identifiable {
    let passage: Passage
    let club: BookClubRead
    /// How far the reader was, as the database was asked with.
    let reached: Double?
    var id: UUID { passage.id }
}

/// The two sheets the reader and the audiobook player share: writing a comment, and opening
/// what clubmates said.
struct PassageSheets: ViewModifier {
    let feed: ClubFeed
    let totalPages: Int?
    @Binding var draft: PassageDraft?
    @Binding var opened: OpenedMark?
    let onPosted: (BookClubRead) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $draft) { draft in
                if let api = feed.api {
                    PassageCommentSheet(api: api, draft: draft, clubs: feed.clubs) { club, _ in onPosted(club) }
                }
            }
            .sheet(item: $opened) { mark in
                if let api = feed.api {
                    PassageSheet(api: api, club: mark.club, passage: mark.passage, totalPages: totalPages, reached: mark.reached,
                                 onChange: feed.changed)
                }
            }
    }
}
