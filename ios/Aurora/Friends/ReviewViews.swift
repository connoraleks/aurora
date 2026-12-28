import SwiftUI

// Reviews friends can answer, as they show: a row in Friends' Activity, the same under a friend
// on a book's page, and the review's own page with the replies under it. Same as
// src/components/review-card.tsx and review-feed-row.tsx on the website, where the replies open
// in place; on a phone they get a page, so the keyboard has room.

/// What you just did to a review on one screen (a cheer, a reply), so every other screen that
/// shows the same review agrees at once instead of after its next load.
@MainActor
@Observable
final class ReviewNews {
    static let shared = ReviewNews()

    private var latest: [UUID: Kept] = [:]

    private struct Kept {
        let card: ReviewCard
        let at: Date
    }

    func note(_ card: ReviewCard) {
        latest[card.id] = Kept(card: card, at: Date())
    }

    /// The card to show: the one noted here, when that is newer than what the screen loaded.
    func current(_ card: ReviewCard, loadedAt: Date?) -> ReviewCard {
        guard let kept = latest[card.id], kept.at > (loadedAt ?? .distantPast) else { return card }
        return kept.card
    }
}

/// Everything under a review's headline, wherever one shows: what they thought, the three
/// cheers, and the way to the replies. While you are partway through the same book the words
/// and the replies stay covered until you finish or ask to see them.
struct ReviewBody: View {
    let card: ReviewCard
    let me: UUID?
    var filterProfanity = true
    /// false where the page shows the review's words itself (your own, on the book's page).
    var words = true
    /// How many lines of the review show before it is cut short (in Activity); nil for all of it.
    var lineLimit: Int? = nil
    /// false on the review's own page, where the replies are right under it.
    var showsReply = true
    /// The reader asked to see it past the spoiler shield.
    @Binding var shown: Bool
    var onCheer: (Cheer, Bool) -> Void

    /// Past "Contains spoilers", which the reviewer set.
    @State private var revealed = false

    private var mine: Bool { card.user.id == me }
    private var covered: Bool { !mine && card.myPercent != nil && !shown }
    private var first: String { Words.firstName(card.user.displayName) }
    private var route: ReviewRoute { ReviewRoute(id: card.id, shown: shown) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if card.waits {
                Text(ReviewAnswers.waitsText(firstName: first))
                    .font(.footnote)
                    .foregroundStyle(Theme.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
                cheers
            } else {
                if words, let tags = ReviewAnswers.tags(moods: card.moods, pace: card.pace) {
                    Text(tags).font(.caption).foregroundStyle(Theme.inkFaint)
                }
                if covered {
                    shield
                } else if words, let text = card.review, !text.isEmpty {
                    if card.reviewHasSpoilers, !revealed {
                        Button("Contains spoilers. Show review") { revealed = true }
                            .font(.footnote)
                            .foregroundStyle(Theme.inkFaint)
                            .buttonStyle(.plain)
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    } else {
                        Text(DiscussionCopy.display(text, filter: filterProfanity))
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                            .lineLimit(lineLimit)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if covered || !showsReply {
                    cheers
                } else {
                    // Side by side when both fit, else the Reply button under the cheers.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            cheers
                            replyButton
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            cheers
                            replyButton
                        }
                    }
                    if let last = card.lastReply, card.replyCount > 0 { preview(last) }
                }
            }
        }
    }

    /// Yours are counts: you don't cheer yourself.
    @ViewBuilder private var cheers: some View {
        let counts = CheerCount.tally(card.cheers, viewer: me)
        if mine {
            CheerCounts(counts: counts)
        } else {
            CheerBar(counts: counts, onToggle: onCheer)
        }
    }

    private var shield: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ReviewAnswers.shieldText(percent: Percent.text(card.myPercent ?? 0), firstName: first, hasWords: card.hasWords))
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Show anyway") { Motion.run { shown = true } }
                .buttonStyle(.smallPill)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceSunken))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    /// "Reply" until somebody has, then how many did: opens the review with its replies.
    private var replyButton: some View {
        NavigationLink(value: route) {
            Label(ReviewAnswers.replyLabel(card.replyCount), systemImage: "bubble.left")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
                .foregroundStyle(Theme.inkMuted)
                .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                // Looks the same size, but taps land up to 8 pt above and below (44 pt in all).
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .padding(.vertical, -8)
        }
        .buttonStyle(.plain)
    }

    /// The newest reply as one line, which opens the rest.
    private func preview(_ last: ReviewCard.LastReply) -> some View {
        NavigationLink(value: route) {
            (Text(Words.firstName(last.authorName)).fontWeight(.semibold).foregroundColor(Theme.inkMuted)
                + Text("  " + DiscussionCopy.display(last.body, filter: filterProfanity)).foregroundColor(Theme.inkFaint))
                .font(.caption)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Into the gap above and below, so the one line is easy to hit.
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .padding(.vertical, -8)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the replies")
    }
}

/// A book a friend finished, rated or reviewed, as one row of Friends' Activity: who and what,
/// the stars, what they thought, the three cheers and the way to the replies. Same as
/// ReviewFeedRow on the website.
struct ReviewActivityRow: View {
    let card: ReviewCard
    let me: UUID?
    var filterProfanity = true
    var onCheer: (Cheer, Bool) -> Void

    @State private var shown = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverLink(bookId: card.book.id, book: card.book, width: 34)
            VStack(alignment: .leading, spacing: 8) {
                ReviewHeadline(card: card, me: me)
                // At accessibility sizes the time goes under the words instead of taking a column.
                if typeSize.isAccessibilitySize { time }
                // A long review is cut short here and whole on its own page.
                ReviewBody(card: card, me: me, filterProfanity: filterProfanity, lineLimit: 6, shown: $shown, onCheer: onCheer)
            }
            if !typeSize.isAccessibilitySize { time }
        }
        .padding(.vertical, 12)
    }

    private var time: some View {
        Text(Timestamp.short(card.at)).font(.caption).foregroundStyle(Theme.inkFaint)
    }
}

/// "Priya finished The Glass Orchard 🎉" and the stars under it. The name opens their profile,
/// the rest the book, as on every row of Activity.
struct ReviewHeadline: View {
    let card: ReviewCard
    let me: UUID?

    var body: some View {
        let verb = ReviewAnswers.verb(card)
        // Your own reads "You", as on the website.
        let who = card.user.id == me
            ? Person(id: card.user.id, username: card.user.username, displayName: "You", avatarUrl: card.user.avatarUrl)
            : card.user
        VStack(alignment: .leading, spacing: 6) {
            FeedLine(user: who, bookId: card.book.id,
                     words: Text("\(verb) ").foregroundColor(Theme.inkMuted)
                         + Text(card.book.title).fontWeight(.semibold).foregroundColor(Theme.ink)
                         + Text(verb == "finished" ? " 🎉" : ""))
            if let rating = card.rating { Stars(rating: rating, size: 12) }
        }
    }
}

/// A review with the replies under it: the page a Reply button, a reply's notification or a
/// cheer on your review opens. Anyone who can see the review may read the replies and add one;
/// a reply can be deleted by its writer and by the reviewer, and reported by everyone else.
struct ReviewView: View {
    let api: AuroraAPI
    let route: ReviewRoute

    @State private var thread: ReviewThread?
    @State private var me: UUID?
    @State private var filterProfanity = true
    @State private var loaded = false
    /// The last load failed (no connection), as against a review that is gone.
    @State private var failed = false
    @State private var shown: Bool
    @State private var draft = ""
    @State private var posting = false
    @State private var error: String?
    @State private var reporting: ReviewReply?
    @State private var removing: ReviewReply?
    @FocusState private var writing: Bool

    init(api: AuroraAPI, route: ReviewRoute) {
        self.api = api
        self.route = route
        _shown = State(initialValue: route.shown)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let thread {
                    reviewCard(thread.review)
                    if !thread.review.waits, !covered(thread.review) { repliesCard(thread) }
                } else if !loaded {
                    LoadingPanels(heights: [200, 160])
                } else if failed {
                    TryAgainView(message: "Couldn't load this review. Check your connection and try again.") { await load() }
                        .frame(maxWidth: .infinity)
                } else {
                    EmptyNote("That review isn't there anymore", detail: "It was taken down, or its book was made private.")
                        .glassPanel()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .coverBackdrop(thread?.review.book.coverURL)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .usageScreen("Review")
        .refreshable { await load() }
        .task(id: route.id) { await load() }
        .sheet(item: $reporting) { reply in
            ReportSheet(api: api, subject: .reviewReply, subjectId: reply.id, title: "Report reply")
        }
        .confirmationDialog("Delete this reply?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { reply in
            Button("Delete", role: .destructive) { remove(reply) }
        } message: { _ in
            Text("It's deleted for good.")
        }
        .errorAlert($error)
    }

    private func covered(_ card: ReviewCard) -> Bool {
        card.user.id != me && card.myPercent != nil && !shown
    }

    // MARK: The review

    private func reviewCard(_ card: ReviewCard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                BookCoverLink(bookId: card.book.id, book: card.book, width: 44)
                VStack(alignment: .leading, spacing: 6) {
                    ReviewHeadline(card: card, me: me)
                    Text(ProfileSpaceRules.noteTime(card.at)).font(.caption).foregroundStyle(Theme.inkFaint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ReviewBody(card: card, me: me, filterProfanity: filterProfanity, showsReply: false, shown: $shown) { cheer, give in
                toggleCheer(cheer, give: give)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    // MARK: The replies

    private func repliesCard(_ thread: ReviewThread) -> some View {
        let card = thread.review
        let mine = card.user.id == me
        let first = Words.firstName(card.user.displayName)
        return BookPageCard(title: "Replies") {
            if thread.replies.isEmpty {
                Text(mine ? "No replies yet." : "No replies yet. Be the first.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(thread.replies) { reply in
                        row(reply, reviewer: card.user.id)
                        if reply.id != thread.replies.last?.id { RowDivider() }
                    }
                }
            }
            if me != nil { composer(placeholder: mine ? "Answer your friends\u{2026}" : "Reply to \(first)\u{2026}") }
            if !mine {
                NavigationLink(value: ChatRoute.friend(card.user.username)) {
                    Text("Message \(first) privately instead")
                        .font(.footnote)
                        .underline()
                        .foregroundStyle(Theme.inkFaint)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func composer(placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(placeholder, text: $draft, axis: .vertical)
                .lineLimit(2 ... 6)
                .focused($writing)
                .glassField()
                .onChange(of: draft) { _, new in
                    if new.count > ReviewAnswers.replyMax { draft = String(new.prefix(ReviewAnswers.replyMax)) }
                }
            HStack {
                // Only once the end is near, as on the website.
                if draft.count > ReviewAnswers.replyMax - 200 {
                    Text("\(draft.count)/\(ReviewAnswers.replyMax)").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
                }
                Spacer()
                Button(posting ? "Posting\u{2026}" : "Reply") { post() }
                    .buttonStyle(.pill)
                    .disabled(posting || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .staysAboveKeyboard(while: writing)
    }

    /// One reply: Delete for its writer and for the reviewer, Report for everyone but its writer.
    private func row(_ reply: ReviewReply, reviewer: UUID) -> some View {
        let name = reply.author.displayName
        let mine = reply.author.id == me
        let canRemove = mine || reviewer == me
        return HStack(alignment: .top, spacing: 10) {
            PersonLink(username: reply.author.username, reach: 7) {
                SmallAvatar(url: reply.author.avatarUrl, name: name, size: 30)
            }
            .accessibilityLabel("\(name)'s profile")
            VStack(alignment: .leading, spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) { byline(reply, reviewer: reviewer) }
                    VStack(alignment: .leading, spacing: 2) { byline(reply, reviewer: reviewer) }
                }
                Text(DiscussionCopy.display(reply.body, filter: filterProfanity))
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if me == nil {
                EmptyView()
            } else if mine {
                RowAction(title: "Delete") { removing = reply }
            } else if canRemove {
                Menu {
                    Button("Delete", systemImage: "trash", role: .destructive) { removing = reply }
                    Button("Report", systemImage: "flag") { reporting = reply }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44)
                }
                .accessibilityLabel("More for \(name)'s reply")
            } else {
                RowAction(title: "Report") { reporting = reply }
            }
        }
        .padding(.vertical, 10)
        // Where a reply has a ⋯ (someone's reply under your review), holding it opens the same menu.
        .heldMenu(when: canRemove && !mine) {
            Button("Delete", systemImage: "trash", role: .destructive) { removing = reply }
            Button("Report", systemImage: "flag") { reporting = reply }
        }
    }

    @ViewBuilder private func byline(_ reply: ReviewReply, reviewer: UUID) -> some View {
        Text(reply.author.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
        if reply.author.id == reviewer { TagBadge(text: "Reviewer") }
        Text(ProfileSpaceRules.noteTime(reply.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
    }

    // MARK: Loading and saving

    private func load() async {
        async let fresh = api.reviewThread(route.id)
        async let profile = api.editableProfile()
        me = try? await api.currentUserId()
        do {
            let answer = try await fresh
            thread = answer
            failed = false
            if let answer { ReviewNews.shared.note(answer.review) }
        } catch {
            // A failed reload keeps the review already showing, rather than reading as gone.
            failed = thread == nil
        }
        if let p = try? await profile { filterProfanity = p.filterProfanity }
        loaded = true
    }

    /// Shows the cheer at once, then saves; loads again only if saving fails.
    private func toggleCheer(_ cheer: Cheer, give: Bool) {
        guard let me, let card = thread?.review else { return }
        let next = card.cheered(cheer, by: me, given: give)
        thread?.review = next
        ReviewNews.shared.note(next)
        Task {
            do {
                try await api.setReviewCheer(cheer, on: card.id, given: give)
                AchievementCenter.shared.somethingSaved()
            } catch {
                self.error = "Couldn't send that cheer."
                // Back to what the server has, here and on the screens that show the same review.
                thread?.review = card
                ReviewNews.shared.note(card)
                await load()
            }
        }
    }

    private func post() {
        posting = true
        let words = draft
        Task {
            let ok = await performed($error) { try await api.postReviewReply(copyId: route.id, body: words) }
            if ok {
                draft = ""
                writing = false
                Haptics.success()
            }
            posting = false
            await load()
        }
    }

    private func remove(_ reply: ReviewReply) {
        Task {
            await perform($error) { try await api.deleteReviewReply(reply.id) }
            await load()
        }
    }
}
