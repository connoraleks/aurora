import SwiftUI

// Starting a club's next book, for its admins: on the Winner step, the club page and in Up next.
// The website's is src/components/start-club-book.tsx.

/// "Start Stoner now?", in the place of the button that asked: the book being read ends for
/// everyone, so it asks first, with the day to finish the new one by in the same question.
struct StartQuestion: View {
    let api: AuroraAPI
    let book: ClubBook
    /// The book being read, which ends; nil for none.
    let current: String?
    let onCancel: () -> Void
    let onStarted: () async -> Void
    @State private var day: Date
    @State private var dated = true
    @State private var starting = false
    @State private var error: String?
    @AccessibilityFocusState private var reads: Bool
    @Environment(\.showsStartQuestion) private var show
    fileprivate static let anchor = "start-question"
    private let days: ClosedRange<Date>

    init(api: AuroraAPI, book: ClubBook, current: String?, onCancel: @escaping () -> Void, onStarted: @escaping () async -> Void) {
        self.api = api
        self.book = book
        self.current = current
        self.onCancel = onCancel
        self.onStarted = onStarted
        let today = FinishDateSheet.localDay.string(from: .now)
        // The day it already has, unless that has passed.
        let start = book.finishBy.flatMap { $0 >= today ? $0 : nil } ?? BuddySchedule.addDays(today, ClubHub.finishDays)
        _day = State(initialValue: Self.local(start))
        days = Self.local(today) ... Self.local(FinishPlan.latest(today: today))
    }

    /// The picker works in the phone's zone, so its days are read and written there too.
    private static func local(_ day: String) -> Date { FinishDateSheet.localDay.date(from: day) ?? .now }

    var body: some View {
        let asked = ClubBooks.startQuestion(book.book.title, ending: current)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(asked.question).font(Theme.display(20)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($reads)
                if let detail = asked.detail { Text(detail).font(.footnote).foregroundStyle(Theme.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                RowDivider()
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        finishLabel.lineLimit(1)
                        Spacer(minLength: 8)
                        finishDay
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        finishLabel.fixedSize(horizontal: false, vertical: true)
                        finishDay
                    }
                }
                .frame(minHeight: 44)
                RowDivider()
            }
            Text(ClubBooks.startTells).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Button("Start \(book.book.title)", action: start).buttonStyle(.pill)
                    Button(ClubBooks.notYet, action: onCancel).buttonStyle(.pillSecondary)
                }
                VStack(spacing: 10) {
                    Button("Start \(book.book.title)", action: start).buttonStyle(.pillWide)
                    Button(ClubBooks.notYet, action: onCancel).buttonStyle(.pillSecondaryWide)
                }
            }
        }
        .sunkenPanel()
        .disabled(starting)
        .errorAlert($error)
        .id(Self.anchor)
        .onAppear {
            reads = true
            show()
        }
    }

    private var finishLabel: some View {
        Text("Finish \(book.book.title) by").font(.subheadline).foregroundStyle(Theme.ink)
    }

    /// Side by side, or one under the other where the largest text leaves no room for both.
    private var finishDay: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { finishChoices }
            VStack(alignment: .leading, spacing: 8) { finishChoices }
        }
    }

    @ViewBuilder private var finishChoices: some View {
        if dated {
            DatePicker("Finish \(book.book.title) by", selection: $day, in: days, displayedComponents: .date)
                .labelsHidden()
                .fixedSize()
                // It can't wrap: any larger and it's wider than the folded page.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            Button("No date") { Motion.run { dated = false } }.buttonStyle(.smallPill)
        } else {
            Text("No date").font(.subheadline).foregroundStyle(Theme.inkMuted)
            Button("Set a date") { Motion.run { dated = true } }.buttonStyle(.smallPill)
                .accessibilityLabel("Set a day to finish \(book.book.title) by")
        }
    }

    private func start() {
        guard !starting else { return }
        starting = true
        Task {
            let finishBy = dated ? FinishDateSheet.localDay.string(from: day) : nil
            if await performed($error, { try await api.startClubBook(book.id, finishBy: finishBy) }) {
                Haptics.success()
                await onStarted()
            }
            starting = false
        }
    }
}

/// The Winner step's own: a panel with one full button, and what's being read over it.
struct StartClubBook<Above: View>: View {
    let api: AuroraAPI
    let book: ClubBook
    let current: String?
    let onStarted: () async -> Void
    @ViewBuilder var above: Above
    @State private var asking = false

    var body: some View {
        if asking {
            StartQuestion(api: api, book: book, current: current, onCancel: { Motion.run { asking = false } }, onStarted: onStarted)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                above
                Button("Start \(book.book.title)") { Motion.run { asking = true } }.buttonStyle(.pillWide)
                Text(ClubBooks.waitsUntilStarted(book.book.title))
                    .font(.footnote).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
            .sunkenPanel()
        }
    }
}

/// The vote's winner on the club's page while it waits in Up next. Admins start it here.
struct WaitingWinnerRow: View {
    let api: AuroraAPI
    let clubId: UUID
    let book: ClubBook
    let nominations: Int
    let isAdmin: Bool
    let current: String?
    let onStarted: () async -> Void
    @State private var asking = false

    var body: some View {
        let words = ClubBooks.winnerRow(book.book.title, nominations: nominations, isAdmin: isAdmin, current: current)
        VStack(alignment: .leading, spacing: 14) {
            RowDivider()
            HStack(spacing: 12) {
                BookCoverLink(bookId: book.bookId, book: book.book, width: 40)
                NavigationLink(value: ClubRoute.vote(clubId)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(words.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(words.detail).font(.footnote).foregroundStyle(Theme.inkMuted)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows how the vote went")
                if isAdmin, !asking {
                    Button("Start") { Motion.run { asking = true } }
                        .buttonStyle(.smallPill(selected: true))
                        .accessibilityLabel("Start \(book.book.title)")
                }
            }
            if asking {
                StartQuestion(api: api, book: book, current: current, onCancel: { Motion.run { asking = false } }, onStarted: onStarted)
            }
        }
    }
}

extension EnvironmentValues {
    /// Brings the open question into view: it's taller than the button it takes the place of.
    @Entry var showsStartQuestion: @MainActor () -> Void = {}
}

private struct ShowsStartQuestion: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.environment(\.showsStartQuestion) {
                Task {
                    // Once the question has its room on the page.
                    try? await Task.sleep(for: .milliseconds(100))
                    // Taller than the screen in the largest text: from its first line, then.
                    Motion.run { proxy.scrollTo(StartQuestion.anchor, anchor: typeSize.isAccessibilitySize ? .top : .center) }
                }
            }
        }
    }
}

extension View {
    /// On a page's scroll view: a `StartQuestion` in it scrolls to where all of it shows.
    func showsStartQuestion() -> some View { modifier(ShowsStartQuestion()) }

    /// A darker panel inside a card, for the one thing to decide in it.
    func sunkenPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background { shape.fill(Theme.surfaceSunken) }
            .overlay { shape.stroke(Theme.line).allowsHitTesting(false) }
    }
}
