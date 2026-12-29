import SwiftUI

/// The replies under a friend's review or a shelf they shared, and the box to add one: the same
/// rows, Delete and Report wherever it shows, so the two can't drift apart. What it sits under
/// says whose it is (they get the badge and may take any reply down), what the badge reads and
/// what a report is filed as. Same as ReplyList in src/components/reply-thread.tsx.
struct ReplyThread: View {
    let api: AuroraAPI
    let replies: [ThreadReply]
    /// Whose review or shelf this is under.
    let owner: Person
    /// "Reviewer", "Shelf owner".
    let ownerBadge: String
    let reportSubject: ReportSubject
    let me: UUID?
    var filterProfanity = true
    /// false for somebody who may read the thread but not add to it.
    var canWrite = true
    /// The longest reply (the database checks the same).
    let limit: Int
    /// What stands in the thread's place while nobody has answered.
    let empty: String
    let post: (String) async throws -> Void
    let remove: (UUID) async throws -> Void
    /// Loads the thread again, after a reply went up or came down.
    let reload: () async -> Void

    @State private var draft = ""
    @State private var posting = false
    @State private var error: String?
    @State private var reporting: ThreadReply?
    @State private var removing: ThreadReply?
    @FocusState private var writing: Bool

    private var mine: Bool { owner.id == me }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if replies.isEmpty {
                Text(empty)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(replies) { reply in
                        row(reply)
                        if reply.id != replies.last?.id { RowDivider() }
                    }
                }
            }
            if me != nil, canWrite {
                composer(placeholder: mine ? "Answer your friends\u{2026}" : "Reply to \(Words.firstName(owner.displayName))\u{2026}")
            }
        }
        .sheet(item: $reporting) { reply in
            ReportSheet(api: api, subject: reportSubject, subjectId: reply.id, title: "Report reply")
        }
        .confirmationDialog("Delete this reply?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { reply in
            Button("Delete", role: .destructive) { take(reply) }
        } message: { _ in
            Text("It's deleted for good.")
        }
        .errorAlert($error)
    }

    private func composer(placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(placeholder, text: $draft, axis: .vertical)
                .lineLimit(2 ... 6)
                .focused($writing)
                .glassField()
                .onChange(of: draft) { _, new in
                    if new.count > limit { draft = String(new.prefix(limit)) }
                }
            HStack {
                // Only once the end is near, as on the website.
                if draft.count > limit - 200 {
                    Text("\(draft.count)/\(limit)").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
                }
                Spacer()
                Button(posting ? "Posting\u{2026}" : "Reply") { send() }
                    .buttonStyle(.pill)
                    .disabled(posting || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .staysAboveKeyboard(while: writing)
    }

    /// One reply: Delete for its writer and for whoever it is under, Report for everyone but its writer.
    private func row(_ reply: ThreadReply) -> some View {
        let name = reply.author.displayName
        let own = reply.author.id == me
        let canRemove = own || mine
        return HStack(alignment: .top, spacing: 10) {
            PersonLink(username: reply.author.username, reach: 7) {
                SmallAvatar(url: reply.author.avatarUrl, name: name, size: 30)
            }
            .accessibilityLabel("\(name)'s profile")
            VStack(alignment: .leading, spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) { byline(reply) }
                    VStack(alignment: .leading, spacing: 2) { byline(reply) }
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
            } else if own {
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
        // Where a reply has a ⋯ (someone's reply under yours), holding it opens the same menu.
        .heldMenu(when: canRemove && !own) {
            Button("Delete", systemImage: "trash", role: .destructive) { removing = reply }
            Button("Report", systemImage: "flag") { reporting = reply }
        }
    }

    @ViewBuilder private func byline(_ reply: ThreadReply) -> some View {
        Text(reply.author.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
        if reply.author.id == owner.id { TagBadge(text: ownerBadge) }
        Text(ProfileSpaceRules.noteTime(reply.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
    }

    private func send() {
        posting = true
        let words = draft
        Task {
            let ok = await performed($error) { try await post(words) }
            if ok {
                draft = ""
                writing = false
                Haptics.success()
            }
            posting = false
            await reload()
        }
    }

    private func take(_ reply: ThreadReply) {
        Task {
            await perform($error) { try await remove(reply.id) }
            await reload()
        }
    }
}

/// "Reply" until somebody has, then how many did: the pill beside the cheers that leads to the
/// replies, under a review and under a shared shelf.
struct ReplyCountLabel: View {
    let count: Int

    var body: some View {
        Label(ReviewAnswers.replyLabel(count), systemImage: "bubble.left")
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
}

/// The newest reply as one line, where a row of Activity leads to the rest.
struct LastReplyLine: View {
    let last: ReviewCard.LastReply
    var filterProfanity = true

    var body: some View {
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
}
