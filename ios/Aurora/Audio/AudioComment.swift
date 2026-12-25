import SwiftUI

/// The spots a comment from the player can be about, and which of a club's marks is going by.
/// Pure, so it can be tested without a player.
enum HeardSpots {
    /// How long a mark stays up after the audio passes it.
    static let lingers: Double = 120

    /// "Last 30 sec", "Last 2 min" and "This chapter", ending where the audio is (the chapter
    /// where it ends, so nobody reads about it before then). `percent` is the book's percent at
    /// a second of the audio.
    static func scopes(at position: Double, chapter: (title: String, range: ClosedRange<Double>)?,
                       percent: (Double) -> Double) -> [PassageDraft.Scope] {
        let to = Passages.up(percent(position))
        func last(_ seconds: Double, _ label: String) -> PassageDraft.Scope {
            let from = min(to, Passages.up(percent(max(0, position - seconds))))
            return PassageDraft.Scope(label: label, spot: PassageSpot(kind: .audio, from: from, to: to, label: chapter?.title))
        }
        var scopes = [last(30, "Last 30 sec"), last(120, "Last 2 min")]
        if let chapter {
            let end = Passages.up(percent(chapter.range.upperBound))
            scopes.append(PassageDraft.Scope(
                label: "This chapter", detail: chapter.title,
                spot: PassageSpot(kind: .chapter, from: min(end, Passages.up(percent(chapter.range.lowerBound))), to: end, label: chapter.title)
            ))
        }
        return scopes
    }

    /// The latest mark the audio passed in the last two minutes. `chapterEnds` are percents, in order.
    static func goingBy(_ passages: [Passage], from: Double, to: Double, chapterEnds: [Double], prefs: ClubMarkPrefs) -> Passage? {
        func shows(_ p: Passage) -> Double {
            guard prefs.waitForChapter else { return p.anchorPercent }
            // Saved rounded up to a hundredth, so one at a chapter's very end is just past it.
            return max(p.anchorPercent, chapterEnds.first { $0 >= p.anchorPercent - 0.011 } ?? 100)
        }
        return passages
            .filter { prefs.marks($0, chapterEnd: 0, reached: 100) && shows($0) > from && shows($0) <= to }
            .max { shows($0) < shows($1) }
    }
}

/// The reader's clubs in the audiobook player: commenting on what was just heard, and what
/// clubmates said there. Nothing shows for a book none of their clubs is on.
@MainActor
@Observable
final class AudioClub {
    let feed: ClubFeed
    var draft: PassageDraft?
    var opened: OpenedMark?
    @ObservationIgnored private let player = AudiobookPlayer.shared

    init(api: AuroraAPI?) {
        feed = ClubFeed(api: api)
    }

    var isOn: Bool { feed.api != nil && !feed.clubs.isEmpty }

    func start(bookId: UUID?) {
        feed.start(bookId: bookId, reached: { [weak self] in self?.reached })
    }

    /// Nil after skipping away from their place: that isn't listening.
    private var reached: Double? {
        player.isAwayFromPlace ? nil : Passages.up(player.exactPercent(at: player.position))
    }

    func comment() {
        Haptics.tap()
        let chapter = player.chapterTitle.map { (title: $0, range: player.chapterRange) }
        draft = PassageDraft(title: "Comment on what you heard",
                             scopes: HeardSpots.scopes(at: player.position, chapter: chapter) { player.exactPercent(at: $0) })
    }

    func goingBy(_ prefs: ClubMarkPrefs) -> ClubFeed.Mark? {
        guard !player.isAwayFromPlace, !feed.marks.isEmpty else { return nil }
        let found = HeardSpots.goingBy(
            feed.marks.map(\.passage),
            from: player.exactPercent(at: player.position - HeardSpots.lingers),
            to: Passages.up(player.exactPercent(at: player.position)),
            chapterEnds: player.chapters.dropFirst().map { player.exactPercent(at: $0.start) } + [100],
            prefs: prefs
        )
        return found.flatMap { passage in feed.marks.first { $0.id == passage.id } }
    }

    func open(_ mark: ClubFeed.Mark) {
        Haptics.tap()
        opened = OpenedMark(passage: mark.passage, club: mark.club, reached: reached)
    }
}

/// What clubmates said about the spot going by, on the cover's corner: it comes and goes
/// without moving the buttons.
struct ClubGoingBy: View {
    let club: AudioClub
    @AppStorage(ClubMarkPrefs.showKey) private var show = true
    @AppStorage(ClubMarkPrefs.reactionsKey) private var reactions = true
    @AppStorage(ClubMarkPrefs.waitKey) private var waits = false

    var body: some View {
        let mark = club.goingBy(ClubMarkPrefs(show: show, reactions: reactions, waitForChapter: waits))
        ZStack {
            if let mark, let chip = ClubMarkChip(mark.passage, showsReactions: reactions) {
                Button { club.open(mark) } label: {
                    HStack(spacing: 6) {
                        if let emoji = chip.emoji { Text(emoji) } else { Image(systemName: "bubble.left.fill") }
                        Text("\(chip.count)").monospacedDigit()
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minWidth: 56, minHeight: 44)
                    .readerGlass(in: Capsule(), interactive: true)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chip.spoken)
                .accessibilityHint("Opens what your club said here")
                .transition(.opacity)
            }
        }
        .settles(on: mark?.id)
    }
}
