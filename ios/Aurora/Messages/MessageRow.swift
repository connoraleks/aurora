import SwiftUI

/// One row of a chat: the time above a stretch of talk, a line of the club's news, a message, or one on its way out.
struct ChatItemView: View {
    let item: ChatModel.Item
    let model: ChatModel
    let perform: (MessageAction, ChatMessage) -> Void
    /// Shows the message a reply answers.
    let jump: (UUID) -> Void

    var body: some View {
        switch item {
        case .row(.time(_, let label)):
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.inkFaint)
                .padding(.top, 16)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
        case .row(.message(let message, let first)):
            if message.isEvent {
                EventLine(message: message, model: model)
            } else {
                MessageRow(message: message, first: first, model: model, perform: perform, jump: jump)
            }
        case .outgoing(let message):
            OutgoingRow(message: message, model: model)
        }
    }
}

/// "Sam scheduled a meeting": the club's own news, leading to its page.
private struct EventLine: View {
    let message: ChatMessage
    let model: ChatModel

    var body: some View {
        if let event = message.event {
            let words = Text(Chat.eventLine(event, name: model.isMine(message) ? "You" : message.authorName))
            let place = model.conversation?.club.flatMap { Chat.eventDestination(event, clubId: $0.id, author: message.author) }
            Group {
                switch place {
                case .club(let route): NavigationLink(value: route) { words.underline() }
                case .book(let id): NavigationLink(value: BookRoute(bookId: id)) { words.underline() }
                case .person(let username): NavigationLink(value: PersonRoute(username: username)) { words.underline() }
                default: words
                }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(Theme.inkMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 24)
        }
    }
}

private struct MessageRow: View {
    let message: ChatMessage
    let first: Bool
    let model: ChatModel
    let perform: (MessageAction, ChatMessage) -> Void
    let jump: (UUID) -> Void

    @Environment(ShelfModel.self) private var library: ShelfModel?

    private var mine: Bool { model.isMine(message) }
    /// What you wrote is on your theme's color, in the ink that goes on it.
    private var ink: Color { mine ? Theme.accentInk : Theme.ink }

    /// What an open message says, with its book's card in the link's place once that's here.
    private var said: (words: String, book: BookSummary?) {
        let words = Chat.shown(message, mine: mine, filter: model.filter)
        guard message.state == .open, let link = Chat.sharedBook(words), let book = model.shared[link.id] else { return (words, nil) }
        return (link.words, book)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if mine { Spacer(minLength: 48) }
            if !mine && model.isClub { photo }
            VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                if !mine && model.isClub && first {
                    PersonLink(username: message.author?.username, reach: 6) {
                        Text(message.authorName).font(.caption.weight(.medium)).foregroundStyle(Theme.inkMuted)
                    }
                    .padding(.horizontal, 4)
                }
                let said = self.said
                if said.book == nil || !said.words.isEmpty || message.reply != nil || message.book != nil {
                    bubble(said.words).heldMenu(when: message.state == .open, corner: MessageBubble<EmptyView>.corner, margin: 0) { menu }
                }
                if let book = said.book {
                    BookLinkCard(book: book, copy: library?.entry(bookId: book.id))
                        .accessibilityCustomContent(Text("Sent"), Text(Chat.time(message)), importance: .high)
                        .opacity(message.hidden ? 0.6 : 1)
                        .heldMenu(corner: MessageBubble<EmptyView>.corner, margin: 0) { menu }
                }
                if !message.reactions.isEmpty { reactions }
                if let foot = Chat.foot(message) {
                    Text(foot).font(.caption2).foregroundStyle(Theme.inkFaint).padding(.horizontal, 4)
                }
            }
            if !mine { Spacer(minLength: 40) }
        }
        .padding(.top, first ? 12 : 4)
    }

    private var photo: some View {
        Group {
            if first {
                PersonLink(username: message.author?.username) {
                    AvatarImage(url: message.author?.avatarUrl, name: message.authorName)
                        .frame(width: 28, height: 28)
                }
                // The name above it says who, and opens the same profile.
                .accessibilityHidden(true)
            } else {
                Color.clear.frame(width: 28, height: 1)
            }
        }
    }

    // MARK: What it says

    @ViewBuilder private func bubble(_ words: String) -> some View {
        switch message.state {
        case .deleted, .hidden:
            MessageBubble(look: .empty) {
                Text(Chat.gone(message.state)).font(.footnote).italic().foregroundStyle(Theme.inkFaint)
            }
        case .covered:
            MessageBubble(look: .covered) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "lock.fill").font(.caption).accessibilityHidden(true)
                    Text(Chat.coverLine(message.book?.title ?? "a book", percent: message.percent ?? 100)).font(.footnote)
                }
                .foregroundStyle(Theme.inkMuted)
                if message.canReveal {
                    Button("Show anyway") { Task { await model.reveal(message) } }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.pageAccent)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle().inset(by: -6))
                }
            }
        case .open:
            MessageBubble(look: mine ? .mine : .theirs) {
                if let reply = message.reply { quote(reply) }
                if let book = message.book {
                    NavigationLink(value: BookRoute(bookId: book.id)) {
                        Text(book.title + (message.percent.map { " · \(Percent.text($0))" } ?? ""))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(mine ? AnyShapeStyle(Theme.accentInk) : AnyShapeStyle(.pageAccent))
                            .multilineTextAlignment(.leading)
                            .contentShape(Rectangle().inset(by: -8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the book's page")
                }
                if !words.isEmpty {
                    Text(linked(words)).font(.callout).foregroundStyle(ink).tint(ink)
                        .fixedSize(horizontal: false, vertical: true)
                        // On screen it comes with a swipe or the menu.
                        .accessibilityCustomContent(Text("Sent"), Text(Chat.time(message)), importance: .high)
                }
            }
            .opacity(message.hidden ? 0.6 : 1)
        }
    }

    private func quote(_ reply: ChatMessage.Reply) -> some View {
        Button { jump(reply.id) } label: {
            HStack(spacing: 8) {
                Capsule().fill(mine ? Theme.accentInk : Theme.lineStrong).frame(width: 2)
                VStack(alignment: .leading, spacing: 1) {
                    Text(reply.authorName ?? Chat.formerMember).fontWeight(.semibold)
                    Text(reply.body.map { DiscussionCopy.display($0, filter: model.filter) } ?? Chat.gone(reply.state)).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
            }
            .font(.caption)
            .foregroundStyle(mine ? Theme.accentInk : Theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("In reply to \(reply.authorName ?? Chat.formerMember)")
    }

    /// The words, with web addresses as links.
    private func linked(_ words: String) -> AttributedString {
        Chat.parts(words).reduce(into: AttributedString()) { all, part in
            var text = AttributedString(part.text)
            if let url = part.url {
                text.link = url
                text.underlineStyle = .single
            }
            all += text
        }
    }

    private var reactions: some View {
        FlowLayout(spacing: 6) {
            ForEach(message.reactions, id: \.kind) { reaction in
                let label = DiscussionCopy.reactionLabels[reaction.kind] ?? reaction.kind
                Button { react(reaction.kind, !reaction.mine) } label: {
                    Text("\(label) \(reaction.count)").font(.caption.weight(.semibold)).rollsNumber(reaction.count)
                }
                .buttonStyle(.smallPill(selected: reaction.mine))
                .disabled(!model.canWrite)
                .accessibilityLabel("\(label), \(reaction.count)")
                .accessibilityAddTraits(reaction.mine ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func react(_ kind: String, _ on: Bool) {
        Haptics.tap()
        Task { await model.react(message, kind: kind, on: on) }
    }

    // MARK: Its menu

    @ViewBuilder private var menu: some View {
        Section("Sent \(Chat.time(message))") { actions }
    }

    @ViewBuilder private var actions: some View {
        if model.canWrite {
            ControlGroup {
                ForEach(DiscussionCopy.reactions, id: \.self) { kind in
                    let on = message.reactions.contains { $0.kind == kind && $0.mine }
                    Toggle(DiscussionCopy.reactionLabels[kind] ?? kind, systemImage: DiscussionCopy.reactionSymbols[kind] ?? "heart",
                           isOn: Binding(get: { on }, set: { react(kind, $0) }))
                }
            }
            Button("Reply", systemImage: "arrowshape.turn.up.left") { perform(.reply, message) }
        }
        Button("Copy", systemImage: "doc.on.doc") {
            UIPasteboard.general.string = Chat.shown(message, mine: mine, filter: model.filter)
        }
        if mine && !message.hidden {
            Button("Edit", systemImage: "pencil") { perform(.edit, message) }
        }
        if message.book == nil && !message.hidden { spoiler }
        if message.book != nil && (mine || (model.isAdmin && message.coveredByOther)) {
            Button("Uncover for everyone", systemImage: "eye") { Task { await model.uncover(message) } }
        }
        Divider()
        if mine {
            Button("Delete", systemImage: "trash", role: .destructive) { perform(.delete, message) }
        } else {
            if model.isClub && model.isAdmin {
                Button(message.hidden ? "Unhide" : "Hide from the club", systemImage: message.hidden ? "eye" : "eye.slash") {
                    Task { await model.hide(message, hidden: !message.hidden) }
                }
            }
            Button("Report", systemImage: "flag") { perform(.report, message) }
        }
    }

    /// Covers the message for whoever hasn't got there: at once when there's one book it can be.
    @ViewBuilder private var spoiler: some View {
        let books = model.books
        if books.count == 1 {
            Button("Mark as a spoiler", systemImage: "lock") { Task { await model.cover(message, book: books[0].id) } }
        } else if !books.isEmpty {
            Menu("Mark as a spoiler", systemImage: "lock") {
                Section("Which book does it spoil?") {
                    ForEach(books) { book in
                        Button(book.title) { Task { await model.cover(message, book: book.id) } }
                    }
                }
            }
        }
    }
}

/// A book someone shared by its link: its cover, who wrote it and where it stands in your own
/// library. Opens its page.
private struct BookLinkCard: View {
    let book: BookSummary
    let copy: ShelfEntry?

    var body: some View {
        NavigationLink(value: BookRoute(bookId: book.id)) {
            MessageBubble(look: .theirs) {
                HStack(spacing: 12) {
                    BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 48)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title).font(.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(3)
                        if !book.authors.isEmpty {
                            Text(book.authors.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2)
                        }
                        if let copy { ShelfMark(mine: .init(status: copy.status, percent: copy.progressPercent)) }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3)
                .frame(maxWidth: 260)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the book's page")
    }
}

/// The shape a message sits in.
struct MessageBubble<Content: View>: View {
    enum Look { case mine, theirs, covered, empty }

    static var corner: CGFloat { 18 }

    let look: Look
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        VStack(alignment: .leading, spacing: 4) { content }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background {
                switch look {
                case .mine: shape.fill(Theme.accent)
                // Solid, or the messages under it show through while it's lifted with its menu.
                case .theirs: shape.fill(Theme.bg).overlay(shape.fill(Theme.surface))
                case .covered, .empty: Color.clear
                }
            }
            .overlay {
                switch look {
                case .mine: EmptyView()
                case .theirs, .empty: shape.strokeBorder(Theme.line)
                case .covered: shape.strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                }
            }
            .modifier(OnCardWhen(filled: look == .mine || look == .theirs))
    }
}

/// A message you just wrote, until it has arrived.
private struct OutgoingRow: View {
    let message: ChatModel.Outgoing
    let model: ChatModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            MessageBubble(look: .mine) {
                Text(message.body).font(.callout).foregroundStyle(Theme.accentInk).fixedSize(horizontal: false, vertical: true)
            }
            .opacity(0.7)
            if let problem = message.problem {
                Text(problem).font(.caption).foregroundStyle(Theme.danger).multilineTextAlignment(.trailing)
                HStack(spacing: 8) {
                    Button("Try again") { model.retry(message) }.buttonStyle(.smallPill)
                    Button("Remove") { Motion.run { model.discard(message) } }.buttonStyle(.smallPill)
                }
            } else {
                Text("Sending…").font(.caption2).foregroundStyle(Theme.inkFaint).padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
        .padding(.top, 12)
    }
}
