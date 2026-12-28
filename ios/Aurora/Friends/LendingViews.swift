import SwiftUI

// Lending paper books and comics, wherever it shows outside the shelf itself: "Lend this copy"
// in a book's More, the card on a book you borrowed, friends' copies in Get a copy, and what
// waits in Social's For you. Mirrors src/components/lending.tsx and lending-sections.tsx; the
// rules and the wording are in Lending.swift.

/// The mark of the lending shelf.
enum LendingSymbol {
    static let name = "arrow.left.arrow.right"
}

/// Someone in a loan: who has the book, or who waits for it, with a line under their name and
/// buttons that go below when they don't fit beside it.
struct LoanPersonRow<Actions: View>: View {
    /// Their place on the waitlist.
    var number: Int?
    let person: Person?
    let title: String
    var detail: String?
    @ViewBuilder var actions: Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        identity.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        HStack(spacing: 8) { actions }.fixedSize()
                    }
                    stacked
                }
            }
        }
        .padding(.vertical, 10)
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 10) {
            identity
            FlowLayout(spacing: 8) { actions }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var identity: some View {
        HStack(spacing: 12) {
            if let number {
                Text("\(number)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkFaint)
                    .frame(minWidth: 12)
            }
            SmallAvatar(url: person?.avatarUrl, name: person?.displayName ?? "A friend", size: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                if let detail { Text(detail).font(.caption).foregroundStyle(Theme.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

extension LoanPersonRow where Actions == EmptyView {
    init(number: Int? = nil, person: Person?, title: String, detail: String? = nil) {
        self.init(number: number, person: person, title: title, detail: detail) { EmptyView() }
    }
}

/// A short text with a limit, on the sunken background the app's other notes have.
struct LoanTextField: View {
    let label: String
    let placeholder: String
    var hint: String?
    let max: Int
    @Binding var text: String
    var lines: ClosedRange<Int> = 1 ... 4

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(lines)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceSunken))
                .accessibilityLabel(label)
                .onChange(of: text) { _, new in
                    if new.count > max { text = String(new.prefix(max)) }
                }
            if let hint {
                Text(hint).font(.caption).foregroundStyle(Theme.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Your copy

/// "Lend this copy" in a book's More: the switch and its choices, or who has it and who waits.
/// Left out for a copy that is a friend's.
struct LendRow: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    let today: String
    @Environment(ShelfModel.self) private var shelf

    var body: some View {
        let copy = shelf.lending.first { $0.userBookId == entry.id }
        if copy != nil || shelf.borrowed(bookId: entry.bookId) == nil {
            BookMoreRow(icon: LendingSymbol.name, label: "Lend this copy", value: Lending.rowValue(copy)) {
                LendRowContent(api: api, entry: entry, copy: copy, isPrivate: shelf.privateCopies.contains(entry.id), today: today)
            }
            .id("lend")
        }
    }
}

/// The same, from the menu behind a book: how your copy is lent, who has it and who waits.
struct LendSheet: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    @Environment(ShelfModel.self) private var shelf
    @State private var typing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: entry.coverUrl.flatMap(URL.init(string:)), width: 56)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.book.title).font(Theme.display(20)).foregroundStyle(Theme.ink)
                            if let author = entry.book.authors.first {
                                Text(author).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                    LendRowContent(
                        api: api, entry: entry, copy: shelf.lending.first { $0.userBookId == entry.id },
                        isPrivate: shelf.privateCopies.contains(entry.id), today: Lending.today(), typing: $typing
                    )
                    .glassPanel()
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .readableColumn()
            }
            .ambientBackground()
            .scrollContentBackground(.hidden)
            .navigationTitle("Lend this copy")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose(unsaved: typing)
        .followsAppTheme()
    }
}

private struct LendRowContent: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    let copy: MyCopy?
    let isPrivate: Bool
    let today: String
    /// Words typed and not saved yet, for a sheet that asks before they are lost.
    var typing: Binding<Bool> = .constant(false)

    /// The switch and the reminder as they were just set, until the answer is back.
    private struct Choice: Equatable {
        var on: Bool
        var days: Int?
    }

    @Environment(ShelfModel.self) private var shelf
    @State private var ahead: Choice?
    @State private var note = ""
    @State private var askingBack = false
    @State private var backNote = ""
    @State private var takingOff = false
    @State private var busy = false
    /// Your library is set to Only me: nobody would see it.
    @State private var libraryHidden = false
    @State private var error: String?

    private var waiting: [LoanRequest] { copy?.waiting ?? [] }
    private var choice: Choice { ahead ?? Choice(on: copy?.on ?? false, days: copy?.on == true ? copy?.remindDays : LendingRules.remindFirst) }
    private var typedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var unsaved: Bool { (choice.on && typedNote != (copy?.note ?? "")) || (askingBack && !backNote.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let loan = copy?.loan {
                out(loan)
            } else if copy?.kept == true {
                kept
            }
            if !waiting.isEmpty { waitlist }
            if isPrivate {
                words(Lending.privateBook)
            } else {
                settings
                if libraryHidden { words(Lending.hiddenLibrary) }
            }
            Text("\(Lending.promise) \(Lending.paperOnly)").font(.caption).foregroundStyle(Theme.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(busy)
        .onChange(of: copy?.note, initial: true) { _, saved in note = saved ?? "" }
        .onChange(of: unsaved) { _, now in typing.wrappedValue = now }
        .task { libraryHidden = (try? await api.publicPageChoice())?.shelfVisibility == "only_me" }
        .screenConfirmation("Take it off the lending shelf?", isPresented: $takingOff) {
            Button("Take it off", role: .destructive) { save(Choice(on: false, days: choice.days)) }
        } message: {
            Text(waiting.count == 1 ? "One friend is waiting for it, and their request goes away." : "\(waiting.count) friends are waiting for it, and their requests go away.")
        }
        .errorAlert($error)
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func box(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceSunken))
    }

    /// Who has it, how far they are, when it's due, and getting it back.
    private func out(_ loan: MyCopy.Loan) -> some View {
        box {
            HStack(spacing: 12) {
                SmallAvatar(url: loan.person?.avatarUrl, name: loan.person?.displayName ?? "A friend", size: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(Lending.holderLine(loan.person, percent: loan.percent)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let percent = loan.percent, percent > 0 {
                        AuroraProgressBar(fraction: percent / 100, track: Theme.line).accessibilityHidden(true)
                    }
                }
            }
            words(loan.askedBack ? "You asked for it back." : "\(Lending.dueLine(loan.dueOn, today: today)).")
            if askingBack {
                let name = Lending.firstName(loan.person, unknown: "your friend")
                LoanTextField(
                    label: "A word for \(name)", placeholder: "No rush, finish it first",
                    hint: "Optional. \(name) gets one friendly message, and the book is yours until you lend it again.",
                    max: LendingRules.messageMax, text: $backNote
                )
                FlowLayout(spacing: 8) {
                    Button("Send") {
                        change { try await api.askForBookBack(loan.id, note: backNote) } then: {
                            askingBack = false
                            backNote = ""
                        }
                    }
                    .buttonStyle(.smallPill(selected: true))
                    Button("Cancel") { Motion.run { askingBack = false } }.buttonStyle(.smallPill)
                }
            } else {
                FlowLayout(spacing: 8) {
                    if !loan.askedBack {
                        Button("Ask for it back") { Motion.run { askingBack = true } }.buttonStyle(.smallPill)
                    }
                    Button("I have it back") { change { try await api.returnLoan(loan.id) } }.buttonStyle(.smallPill)
                }
            }
        }
    }

    /// Home, and yours until you say it can go out again.
    private var kept: some View {
        box {
            words("It's home, and yours for now. " + (waiting.isEmpty ? "Friends can't ask for it until you're done with it." : "Friends stay on the waitlist until you're done with it."))
            Button("Ready to lend again") { change { try await api.readyToLend(copyId: entry.id) } }
                .buttonStyle(.smallPill(selected: true))
        }
    }

    private var waitlist: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("WAITING").font(.caption.weight(.semibold)).tracking(0.8).foregroundStyle(Theme.inkFaint)
                .accessibilityLabel("Waiting")
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(waiting.enumerated()), id: \.element.id) { index, request in
                if index > 0 { RowDivider() }
                let name = request.person?.displayName ?? "A friend"
                LoanPersonRow(
                    number: index + 1, person: request.person, title: name,
                    detail: request.message.map { "“\($0)”" } ?? Lending.asked(request.askedAt, today: today)
                ) {
                    // One at a time: nobody else gets it until it's back.
                    if copy?.loan == nil {
                        Button("Lend it") { change { try await api.answerLoanRequest(request.id, lend: true) } }
                            .buttonStyle(.smallPill(selected: index == 0 && copy?.kept != true))
                            .accessibilityLabel("Lend it: \(name)")
                    }
                    Button("Not now") { change { try await api.sayNotNow(request.id, shelf: shelf) } }
                        .buttonStyle(.smallPill)
                        .accessibilityLabel("Not now: \(name)")
                }
            }
        }
    }

    // MARK: How you lend it

    @ViewBuilder private var settings: some View {
        Toggle(isOn: Binding(get: { choice.on }, set: { on in
            if !on, !waiting.isEmpty { takingOff = true } else { save(Choice(on: on, days: choice.days)) }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Friends can borrow it").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("They see it on the lending shelf and can ask").font(.caption).foregroundStyle(Theme.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Theme.accent)
        .frame(minHeight: 44)
        if choice.on {
            VStack(alignment: .leading, spacing: 8) {
                Text("Remind them after").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                FlowLayout(spacing: 8) {
                    ForEach(LendingRules.remindChoices) { option in
                        let picked = choice.days == option.days
                        Button(option.label) { if !picked { save(Choice(on: true, days: option.days)) } }
                            .buttonStyle(.smallPill(selected: picked))
                            .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Remind them after")
            }
            LoanTextField(label: "Note for whoever has it", placeholder: "Signed, please keep the jacket on", max: LendingRules.noteMax, text: $note)
            if typedNote != (copy?.note ?? "") {
                Button("Save note") { save(choice) }.buttonStyle(.smallPill(selected: true))
            }
        }
    }

    private func save(_ new: Choice) {
        ahead = new
        let words = typedNote
        change { try await api.setLending(copyId: entry.id, on: new.on, remindDays: new.days, note: words) }
    }

    private func change(_ work: @escaping () async throws -> Void, then done: @escaping () -> Void = {}) {
        busy = true
        Task {
            if await performed($error, work) { done() }
            await shelf.reloadLoans()
            ahead = nil
            busy = false
        }
    }
}

// MARK: - A book you borrowed

/// "I gave it back" and, near the day, "Two more weeks".
struct ReturnButtons: View {
    let api: AuroraAPI
    let loan: Borrowing
    let today: String
    let change: (_ work: @escaping () async throws -> Void) -> Void

    var body: some View {
        Button("I gave it back") { change { try await api.returnLoan(loan.id) } }
            .buttonStyle(.smallPill)
            .accessibilityLabel("I gave it back: \(loan.book.title)")
        if Lending.canHaveMoreTime(loan, today: today) {
            Button("Two more weeks") { change { try await api.keepLoanLonger(loan.id) } }
                .buttonStyle(.smallPill)
                .accessibilityLabel("Two more weeks: \(loan.book.title)")
        }
    }
}

/// Under where you are with a book you borrowed: whose it is, when it goes back, and giving it back.
struct BorrowedCard: View {
    let api: AuroraAPI
    let loan: Borrowing
    let today: String
    @Environment(ShelfModel.self) private var shelf
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        let line = Lending.borrowedLine(loan, today: today)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: LendingSymbol.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let detail = line.detail { Text(detail).font(.subheadline).foregroundStyle(Theme.inkMuted) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            FlowLayout(spacing: 8) {
                ReturnButtons(api: api, loan: loan, today: today) { change($0) }
                if let owner = loan.owner {
                    NavigationLink("Message", value: ChatRoute.friend(owner.username))
                        .buttonStyle(.smallPill)
                        .accessibilityLabel("Message \(Lending.firstName(owner))")
                }
            }
            .disabled(busy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .errorAlert($error)
    }

    private func change(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            await perform($error, work)
            await shelf.reloadLoans()
            busy = false
        }
    }
}

// MARK: - A friend's copy

/// Friends' copies you could borrow, first in Get a copy.
struct BorrowOffers: View {
    let copies: [FriendCopy]
    let today: String

    var body: some View {
        VStack(spacing: 0) {
            ForEach(copies) { copy in
                if copy.id != copies.first?.id { RowDivider() }
                let offer = Lending.offer(copy, today: today)
                LoanPersonRow(person: copy.owner, title: offer.title, detail: offer.detail) {
                    NavigationLink(offer.action.rawValue, value: BorrowRoute(copyId: copy.userBookId))
                        .buttonStyle(.smallPill(selected: offer.action == .ask))
                        .accessibilityLabel("\(offer.action.rawValue): \(offer.title)")
                }
            }
        }
        .padding(.vertical, -4)
    }
}

/// One thing to answer in Social's For you: a friend who asked, or a book that should go back soon.
struct LoanInboxRow: View {
    let api: AuroraAPI
    let item: LoanInboxItem
    let change: (_ work: @escaping () async throws -> Void) -> Void
    @Environment(ShelfModel.self) private var shelf

    var body: some View {
        let today = Lending.today()
        HStack(alignment: .top, spacing: 12) {
            BookPageLink(bookId: bookId, fromCover: true) {
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 40)
            }
            .bookMenu(bookId: bookId, title: book.title, author: book.authors.first, coverURL: book.coverURL)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                BookPageLink(bookId: bookId) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                        ForEach(lines(today), id: \.self) { Text($0).font(.caption).foregroundStyle(Theme.inkMuted) }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                FlowLayout(spacing: 8) {
                    switch item {
                    case .request(_, let request, _):
                        Button("Lend it") { change { try await api.answerLoanRequest(request.id, lend: true) } }
                            .buttonStyle(.smallPill(selected: true))
                            .accessibilityLabel("Lend it: \(book.title)")
                        Button("Not now") { change { try await api.sayNotNow(request.id, shelf: shelf) } }
                            .buttonStyle(.smallPill)
                            .accessibilityLabel("Not now: \(book.title)")
                    case .giveBack(let loan):
                        ReturnButtons(api: api, loan: loan, today: today, change: change)
                    }
                }
            }
        }
        .padding(.vertical, 10)
    }

    private var book: SpaceBook {
        switch item {
        case .request(let copy, _, _): copy.book
        case .giveBack(let loan): loan.book
        }
    }

    private var bookId: UUID {
        if case .giveBack(let loan) = item, let mine = loan.myBookId { return mine }
        return book.id
    }

    private func lines(_ today: String) -> [String] {
        switch item {
        case .request(_, let request, let more): [Lending.requestLine(request, more: more)] + (request.message.map { ["“\($0)”"] } ?? [])
        case .giveBack(let loan): [Lending.returnLine(loan, today: today)]
        }
    }
}
