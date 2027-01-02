import Foundation
import Observation
import ReaderKit

/// How far a place in the book is from the pages on screen.
enum NarrationDistance: Equatable {
    case onScreen
    /// This many page turns on (or back, when negative).
    case turns(Int)
    /// Further than a few turns.
    case far
    /// The pages between aren't laid out yet; ask again in a moment.
    case unknown
}

/// What reading along needs from the pages (`PagedReaderController`).
@MainActor
protocol NarrationPages: AnyObject {
    /// Where the reader is: a place on the page showing, or the book's end once its last page is.
    var currentPosition: Position? { get }
    /// The first place on the page (or spread) showing.
    var pageStart: Position? { get }
    /// False while a page is turning, text is selected, a sheet is up or the app is away.
    var canMoveForNarration: Bool { get }
    func narrationDistance(to position: Position) -> NarrationDistance
    func turnForNarration(forward: Bool)
    func goForNarration(to position: Position)
    /// Marks the line being read, and lights up the word or the whole line too when asked, or
    /// takes the marks away (nil, or a line that isn't on screen).
    func markNarration(at position: Position?, showsWord: Bool, showsLine: Bool)
}

/// Hears the audiobook and says what it hears, as text (`SharedSoundEar`).
@MainActor
protocol NarrationEar: AnyObject {
    var onEvent: ((NarrationEarEvent) -> Void)? { get set }
    /// The sound since the last time this was asked, or nil when there's only text to go by.
    func newSound() -> [VoiceFrame]?
    /// How long after this the reader hears it: wireless headphones take a moment.
    var soundDelay: TimeInterval { get }
    func start()
    func stop()
}

extension NarrationEar {
    func newSound() -> [VoiceFrame]? { nil }
    var soundDelay: TimeInterval { 0 }
}

enum NarrationEarEvent: Equatable {
    /// Sound is coming in.
    case started
    /// Words heard: a guess at the sentence under way, or the settled text, and when the last
    /// of them was said (in seconds of `newSound`), when that's known.
    case heard(String, isFinal: Bool, spokenAt: TimeInterval? = nil)
    /// It ended by itself, with why (nil when the reader called it off).
    case ended(String?)
    /// It can't hear this book on this device, and trying again wouldn't change that.
    case unavailable(String)
}

/// Keeps the pages with an audiobook playing in another app, in one of two ways: listening
/// to it through screen sharing, or counting on from the line the reader taps. Or, with no
/// audiobook, moves through the book at the reader's own set speed (`ReadingPacer`).
///
/// It only ever moves the page the way the reader would. When the reader turns or jumps
/// somewhere else themselves the page is theirs, until the narration gets to what they're
/// looking at or they ask to go back to it.
@MainActor
@Observable
final class ReadAlong {
    enum Version: String, CaseIterable, Identifiable {
        case listen, follow, pace
        var id: String { rawValue }
        var label: String {
            switch self {
            case .listen: "Listening"
            case .follow: "Follow along"
            case .pace: "My pace"
            }
        }
    }

    enum Phase: Equatable {
        case off
        /// Follow along: waiting for the reader to tap the line they hear.
        case needsLine
        /// Listening: getting speech-to-text ready, and iOS asking about sharing. My pace:
        /// reading the book's words.
        case starting
        /// Listening, and not (or no longer) sure where in the book it is.
        case finding
        case running
        case paused
        /// Listening ended by itself; the text says why.
        case stopped(String)
    }

    /// The book being read, as reading along needs it.
    struct Book {
        /// Its times are remembered on this device under this name.
        var key: String
        var progress: () async -> BookProgress?
        var words: () async -> BookWords
        /// The audiobook's chapters lined up with this book's, and its length. Nil when it
        /// isn't known, or offline.
        var times: () async -> (chapters: [Chapters.Chapter], audioSeconds: Int?)?
        var makeEar: () -> NarrationEar?
    }

    private(set) var phase: Phase = .off
    private(set) var version: Version
    private(set) var speed: Double
    /// My pace: words a minute.
    private(set) var wordsPerMinute: Int
    private(set) var training: SpeedTraining
    /// My pace stopped to ask, after a long time without a touch: pages that turn by themselves
    /// also log themselves, so it mustn't read on to someone asleep.
    private(set) var asksStillReading = false
    /// The word being spoken glows, along with the mark beside its line.
    private(set) var highlightsWord: Bool
    /// The whole line lights up as well, or instead.
    private(set) var highlightsLine: Bool
    /// Seconds later (or earlier, when negative) the reader likes the glow while listening.
    private(set) var glowDelay: Double
    /// The reader is somewhere else in the book; the page waits for them.
    private(set) var isLookingAway = false
    /// Listening has heard any words at all.
    private(set) var hasHeardWords = false
    /// What the follow-along timing rests on, once it's known.
    private(set) var timing: NarrationPace.Source?
    /// The device can listen, and Listening hasn't been switched off.
    private(set) var canListen: Bool
    /// Listening can't hear this book on this device.
    private(set) var cannotHear = false
    /// The reader has seen what sharing covers (`SharingExplainer`), which comes before iOS asks.
    private(set) var knowsAboutSharing: Bool

    @ObservationIgnored weak var pages: NarrationPages?
    @ObservationIgnored var book: Book?
    /// The book is closed on its cover (book mode).
    @ObservationIgnored var isBookClosed: () -> Bool = { false }
    /// Reading along started or ended, or `keepsScreenOn` changed.
    @ObservationIgnored var onActiveChange: ((Bool) -> Void)?
    /// Whether another app is playing sound (the only thing iOS says about it).
    @ObservationIgnored var isAudioPlaying: () -> Bool = { false }
    /// Where the narrator is, all the while they read, with or without the page.
    @ObservationIgnored var onNarrated: ((Position) -> Void)?
    /// Where the narration is while there's no page to turn (`pageClosed`).
    @ObservationIgnored var onNarratedWithoutPage: ((Position) -> Void)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let ticksItself: Bool
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// Counts starts, so work begun for an earlier one is dropped.
    @ObservationIgnored private var run = 0

    // Follow along
    @ObservationIgnored private var progress: BookProgress?
    @ObservationIgnored private var clock: NarrationClock?
    /// A line tapped before the clock was ready, and when.
    @ObservationIgnored private var waitingLine: (position: Position, at: Date)?
    @ObservationIgnored private var watch = PlaybackWatch()
    @ObservationIgnored private var lastWatched: Date?
    /// The pause was noticed (the audiobook stopped), not asked for here.
    @ObservationIgnored private var pausedByAudio = false

    // Listening
    @ObservationIgnored private var ear: NarrationEar?
    @ObservationIgnored private var heard = HeardWords()
    @ObservationIgnored private var matcher: NarrationMatcher?
    @ObservationIgnored private var follower: NarrationFollower?
    /// When the follower started, for an ear that gives no sound.
    @ObservationIgnored private var followsSince = Date.distantPast

    // My pace
    @ObservationIgnored private var pacer: ReadingPacer?
    @ObservationIgnored private var lastStep: Date?
    @ObservationIgnored private var lastTouched = Date.distantPast
    /// How long it goes on without a touch.
    static let untouchedLimit: TimeInterval = 20 * 60
    /// Time for the eyes to get to the highlight: at the start, and at the top of a new page.
    private static let settlingIn: TimeInterval = 1.2
    private static let nextPage: TimeInterval = 0.4

    /// Where the narration was last known to be, and when: switching versions carries on from it.
    @ObservationIgnored private var narrated: (position: Position, at: Date)?
    /// The reader left the book, and Listening went on without it.
    @ObservationIgnored private(set) var isPageClosed = false
    /// The app was left with the book's page open: another app is showing, or the phone is locked.
    @ObservationIgnored private var isAppAway = false
    /// Since when nobody can have the page in front of them, either way.
    @ObservationIgnored private var awaySince: Date?
    /// When Listening last heard the book, and last heard anyone say anything.
    @ObservationIgnored private var lastFollowed: Date?
    @ObservationIgnored private var lastSpoke: Date?
    /// Stretches with nobody talking, which aren't reading (`paused(since:until:)`).
    @ObservationIgnored private var pauses: [DateInterval] = []
    /// Away from the page there's nothing on screen to say Listening is on, so an audiobook that
    /// was put away mustn't leave the phone sharing for hours. As long as the break that ends a
    /// sitting (Connor, 2026-12-28).
    static let quietLimit: TimeInterval = 10 * 60
    /// The same while somebody is talking, but not from this book: a foreword or an interview
    /// the file leaves out, or another audiobook altogether.
    static let elsewhereLimit: TimeInterval = 30 * 60
    /// Quiet for longer than this is a pause. Narrators take a few seconds between chapters.
    static let pauseStarts: TimeInterval = 30
    private static let keepsPauses: TimeInterval = 12 * 60 * 60
    /// Known longer ago than this, the narration could be anywhere: ask for the line again.
    private static let carryOver: TimeInterval = 30

    private static let versionKey = "readAlong.version"
    private static let speedKey = "readAlong.speed"
    private static let highlightsWordKey = "readAlong.highlightsWord"
    private static let highlightsLineKey = "readAlong.highlightsLine"
    private static let glowDelayKey = "readAlong.glowDelay"
    private static let wordsPerMinuteKey = "readAlong.wordsPerMinute"
    private static let trainingKey = "readAlong.training"
    private static let knowsAboutSharingKey = "readAlong.knowsAboutSharing"
    static let glowDelays: ClosedRange<Double> = -1 ... 1

    init(canListen: Bool, defaults: UserDefaults = .standard, ticksItself: Bool = true, now: @escaping () -> Date = Date.init) {
        self.canListen = canListen
        self.defaults = defaults
        self.ticksItself = ticksItself
        self.now = now
        version = Self.savedVersion(defaults, canListen: canListen)
        knowsAboutSharing = defaults.bool(forKey: Self.knowsAboutSharingKey)
        let savedSpeed = defaults.double(forKey: Self.speedKey)
        speed = savedSpeed > 0 ? NarrationClock.clamp(savedSpeed) : 1
        let savedPace = defaults.integer(forKey: Self.wordsPerMinuteKey)
        wordsPerMinute = savedPace > 0 ? ReadingPacer.clamp(savedPace) : ReadingPacer.usualSpeed
        training = defaults.data(forKey: Self.trainingKey).flatMap { try? JSONDecoder().decode(SpeedTraining.self, from: $0) } ?? SpeedTraining()
        highlightsWord = defaults.object(forKey: Self.highlightsWordKey) as? Bool ?? true
        highlightsLine = defaults.bool(forKey: Self.highlightsLineKey)
        glowDelay = Self.clamp(glowDelay: defaults.double(forKey: Self.glowDelayKey))
    }

    private static func savedVersion(_ defaults: UserDefaults, canListen: Bool) -> Version {
        let saved = defaults.string(forKey: versionKey).flatMap(Version.init) ?? .listen
        return saved == .listen && !canListen ? .follow : saved
    }

    /// The versions there are to choose from.
    var versions: [Version] { Version.allCases.filter { $0 != .listen || canListen } }

    var isActive: Bool {
        switch phase {
        case .off, .stopped: false
        default: true
        }
    }

    /// The page is really following the narrator, so what's read now counts as listened to.
    /// Being switched on isn't enough: with the audiobook quiet, or the reader pages away from
    /// it, they're reading by eye. A page ahead or behind is only somebody turning it themselves.
    var isWithAudiobook: Bool {
        guard version != .pace, phase == .running else { return false }
        if version == .listen, !hearsBook { return false }
        guard !isPageClosed, let pages else { return true }
        guard let narrated else { return false }
        switch pages.narrationDistance(to: narrated.position) {
        case .onScreen: return true
        case .turns(let turns): return abs(turns) == 1
        case .far: return false
        case .unknown: return !isLookingAway
        }
    }

    /// Listening heard this book moments ago, wherever the reader is: on its page, elsewhere in
    /// the book, or in another app. Not while the audiobook is paused.
    var hearsBook: Bool {
        guard version == .listen, phase == .running, let lastFollowed else { return false }
        return now().timeIntervalSince(lastFollowed) <= Self.carryOver
    }

    var saysWhatToDo: Bool {
        switch phase {
        case .off: false
        case .paused where version == .pace: true
        case .running, .paused: isLookingAway
        case .needsLine, .starting, .finding, .stopped: true
        }
    }

    /// There's something to say or press on the page itself. Not while Listening just follows the
    /// narrator: its panel is behind the headphones among the reader's controls.
    var hasPill: Bool {
        switch phase {
        case .off: false
        case .running where version == .listen: isLookingAway
        default: true
        }
    }

    /// Taps on the text pick the line being heard, or the one to read from.
    var takesLineTaps: Bool { version != .listen && isActive }

    /// A paused narrator may start again any moment; a reader who paused has looked up.
    var keepsScreenOn: Bool { isActive && !(version == .pace && phase == .paused) }

    // MARK: - Starting, switching and stopping

    func start() {
        guard book != nil else { return }
        let wasActive = isActive
        endWork()
        isLookingAway = false
        hasHeardWords = false
        switch version {
        case .follow: startFollowing()
        case .listen: startListening()
        case .pace: startPacing()
        }
        if isActive != wasActive { onActiveChange?(isActive) }
        guard ticksItself, isActive else { return }
        ticker = Task { [weak self] in
            var count = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Self.listensEvery))
                guard let self, !Task.isCancelled else { return }
                count += 1
                if count % 3 == 0 { tick() } else { followVoice() }
            }
        }
    }

    /// The other version; while reading along it takes over from the same place.
    func choose(_ version: Version) {
        guard version != self.version, versions.contains(version) else { return }
        // Where the reader is says nothing about where a narrator is.
        if self.version == .pace { narrated = nil }
        self.version = version
        defaults.set(version.rawValue, forKey: Self.versionKey)
        if isActive { start() }
    }

    /// Listening was switched off, or back on, while the book is open. Off ends it, and Follow
    /// along can carry on from the same place. Their own choice of version isn't forgotten.
    func setCanListen(_ canListen: Bool) {
        guard canListen != self.canListen else { return }
        self.canListen = canListen
        if canListen {
            if !isActive { version = Self.savedVersion(defaults, canListen: true) }
        } else if version == .listen {
            let wasActive = isActive
            if wasActive {
                endWork()
                phase = .stopped("Listening is switched off for now.")
            }
            version = .follow
            if wasActive { onActiveChange?(false) }
        }
    }

    func sharingExplained() {
        knowsAboutSharing = true
        defaults.set(true, forKey: Self.knowsAboutSharingKey)
    }

    /// After listening stopped by itself, one tap starts it again (Connor, 2026-12-26). Not when
    /// it was switched off or can't work here: Follow along is what's left.
    var offersListening: Bool { version == .listen && canListen && !cannotHear }

    /// After listening stopped by itself: carry on without it.
    func followInstead() {
        choose(.follow)
        start()
    }

    func stop() {
        let wasActive = isActive
        endWork()
        phase = .off
        narrated = nil
        isLookingAway = false
        if wasActive { onActiveChange?(false) }
    }

    private func endWork() {
        notePause()
        lastSpoke = nil
        lastFollowed = nil
        run += 1
        ticker?.cancel()
        ticker = nil
        remember(clock?.pace)
        clock = nil
        if pacer != nil { changeTraining { $0.finish() } }
        pacer = nil
        asksStillReading = false
        waitingLine = nil
        watch = PlaybackWatch()
        lastWatched = nil
        pausedByAudio = false
        ear?.onEvent = nil
        ear?.stop()
        ear = nil
        matcher = nil
        follower = nil
        heard = HeardWords()
        mark(nil)
    }

    // MARK: - Without the page

    /// The reader left the book for another screen of the app. Listening goes on, since the
    /// narrator does; the other versions end, because nobody is looking at the page they move.
    /// False when nothing goes on.
    func pageClosed() -> Bool {
        pages = nil
        // Still asking iOS about sharing: there's nothing to go on with yet.
        guard version == .listen, phase == .finding || phase == .running else {
            stop()
            return false
        }
        isPageClosed = true
        isLookingAway = false
        updateAway()
        return true
    }

    /// Back on the page, which opens where the narration is.
    func pageOpened() {
        isPageClosed = false
        isAppAway = false
        isLookingAway = false
        updateAway()
    }

    /// The app was left with the page open, or came back.
    func appIsAway(_ isAway: Bool) {
        isAppAway = isAway
        updateAway()
    }

    /// Nobody can have the page in front of them.
    var isAway: Bool { awaySince != nil }

    private func updateAway() {
        if !isPageClosed, !isAppAway { awaySince = nil } else if awaySince == nil { awaySince = now() }
    }

    /// Why Listening is over for a reader who is away from the page, once it is.
    private func reasonToEnd(_ now: Date) -> String? {
        guard version == .listen, phase == .finding || phase == .running, let awaySince else { return nil }
        func isPast(_ limit: TimeInterval, since last: Date?) -> Bool {
            now.timeIntervalSince(max(last ?? .distantPast, awaySince)) > limit
        }
        if isPast(Self.quietLimit, since: lastSpoke) {
            return "Listening ended after \(Int(Self.quietLimit / 60)) minutes without your audiobook."
        }
        if isPast(Self.elsewhereLimit, since: lastFollowed) {
            return "Listening ended after \(Int(Self.elsewhereLimit / 60)) minutes without hearing this book."
        }
        return nil
    }

    // MARK: - Pauses

    /// The pause under way: nobody has said anything for a while. Nil before the first words.
    private var currentPause: DateInterval? {
        guard let lastSpoke, now().timeIntervalSince(lastSpoke) > Self.pauseStarts else { return nil }
        return DateInterval(start: lastSpoke, end: now())
    }

    /// The pause under way is over.
    private func notePause() {
        if let currentPause { pauses.append(currentPause) }
    }

    /// How long the audiobook was paused between two times, which isn't reading. A pause that is
    /// still going on counts only when asked for: until it ends, a page the reader turns
    /// themselves says they are reading on without the narrator.
    func paused(since start: Date, until end: Date, withCurrent: Bool = false) -> TimeInterval {
        // Asked about different stretches by the sitting and by the narrator's timer.
        pauses.removeAll { end.timeIntervalSince($0.end) > Self.keepsPauses }
        return (pauses + (withCurrent ? [currentPause].compactMap { $0 } : [])).reduce(0) { sum, pause in
            sum + max(0, min(end, pause.end).timeIntervalSince(max(start, pause.start)))
        }
    }

    /// Where the narration was last known to be.
    var narratedPlace: Position? { narrated?.position }

    /// Listening ended while the book was closed: its page says why.
    func endedWithoutPage(_ reason: String) {
        guard phase == .off else { return }
        phase = .stopped(reason)
    }

    // MARK: - Follow along

    private func startFollowing() {
        phase = .needsLine
        if let narrated, now().timeIntervalSince(narrated.at) < Self.carryOver {
            waitingLine = narrated
            phase = .running
        }
        prepareClock()
    }

    /// Times from the last time first (they work offline), then the audiobook's own.
    private func prepareClock() {
        guard let book else { return }
        let token = run
        Task {
            guard let progress = await book.progress(), token == run, progress.total > 0 else { return }
            self.progress = progress
            let known = remembered(characters: progress.total)
            use(known ?? NarrationPace(characters: progress.total, chapters: [], audioSeconds: nil))
            guard let times = await book.times(), token == run else { return }
            let fresh = NarrationPace(characters: progress.total, chapters: times.chapters, audioSeconds: times.audioSeconds)
            // The same times as before keep the speed learned from the reader's taps.
            if fresh.place != known?.place { use(fresh) }
        }
    }

    private func use(_ pace: NarrationPace) {
        timing = pace.source
        if clock != nil {
            clock?.use(pace, now: now())
        } else {
            clock = NarrationClock(pace: pace, speed: speed)
            if let line = waitingLine { begin(at: line.position, heardAt: line.at) }
        }
        waitingLine = nil
    }

    /// The reader tapped the line they're hearing. False when the tap isn't for this.
    func tapped(line position: Position) -> Bool {
        guard takesLineTaps else { return false }
        isLookingAway = false
        if version == .pace {
            read(from: position, resting: Self.nextPage)
            return true
        }
        narrated = (position, now())
        phase = .running
        pausedByAudio = false
        if clock == nil {
            waitingLine = (position, now())
        } else {
            begin(at: position, heardAt: now())
        }
        tick()
        return true
    }

    private func begin(at position: Position, heardAt time: Date) {
        guard let progress else { return }
        clock?.start(atCharacter: Double(progress.characters(at: position)), now: time)
        // Nothing is playing yet: wait on that line until it does.
        if watch.isSilent {
            clock?.pause(at: time)
            pausedByAudio = true
            phase = .paused
        }
    }

    func pause() {
        guard phase == .running, version != .listen else { return }
        clock?.pause(at: now())
        pausedByAudio = false
        phase = .paused
        if version == .pace { onActiveChange?(true) }
    }

    func resume() {
        guard phase == .paused else { return }
        clock?.resume(at: now())
        pausedByAudio = false
        // Playing again means reading with it again, wherever the reader had wandered.
        isLookingAway = false
        phase = .running
        if version == .pace {
            touched()
            pacer?.rest(for: Self.nextPage)
            onActiveChange?(true)
        }
        tick()
    }

    func setSpeed(_ speed: Double) {
        self.speed = NarrationClock.clamp(speed)
        defaults.set(self.speed, forKey: Self.speedKey)
        clock?.setSpeed(self.speed, now: now())
    }

    func setHighlightsWord(_ isOn: Bool) {
        highlightsWord = isOn
        defaults.set(isOn, forKey: Self.highlightsWordKey)
        tick()
    }

    func setHighlightsLine(_ isOn: Bool) {
        highlightsLine = isOn
        defaults.set(isOn, forKey: Self.highlightsLineKey)
        tick()
    }

    func setGlowDelay(_ seconds: Double) {
        glowDelay = Self.clamp(glowDelay: seconds)
        defaults.set(glowDelay, forKey: Self.glowDelayKey)
    }

    /// In tenths of a second.
    private static func clamp(glowDelay: Double) -> Double {
        (min(glowDelays.upperBound, max(glowDelays.lowerBound, glowDelay)) * 10).rounded() / 10
    }

    /// Pauses and carries on with the audiobook.
    private func watchPlayback() {
        let now = now()
        if let lastWatched, now.timeIntervalSince(lastWatched) < 0.9 { return }
        lastWatched = now
        switch watch.sample(isPlaying: isAudioPlaying(), now: now) {
        case .paused(let time) where phase == .running:
            clock?.pause(at: time)
            pausedByAudio = true
            phase = .paused
        case .resumed(let time) where phase == .paused && pausedByAudio:
            clock?.resume(at: time)
            pausedByAudio = false
            phase = .running
        default:
            break
        }
    }

    // MARK: - My pace

    private func startPacing() {
        guard let book else { return }
        phase = .starting
        touched()
        if let narrated, now().timeIntervalSince(narrated.at) < Self.carryOver { waitingLine = narrated }
        let token = run
        Task {
            let words = await book.words()
            guard token == run else { return }
            guard words.count > 0 else {
                endWork()
                phase = .stopped("There are no words to pace in this book.")
                onActiveChange?(false)
                return
            }
            pacer = ReadingPacer(book: words, speed: wordsPerMinute)
            if let line = waitingLine?.position {
                waitingLine = nil
                read(from: line, resting: Self.settlingIn)
            } else {
                read(from: pages?.pageStart ?? Position(index: 0, offset: 0), isPageTop: true, resting: Self.settlingIn)
            }
        }
    }

    /// Goes on from this place, now or as soon as the words are ready.
    private func read(from position: Position, isPageTop: Bool = false, resting seconds: TimeInterval) {
        touched()
        guard let book = pacer?.book, var word = book.word(chapter: position.index, offset: position.offset) else {
            waitingLine = (position, now())
            return
        }
        // The end of a word split over two pages belongs to the page before.
        if isPageTop, let place = book.place(of: word), place.chapter == position.index, place.offset < position.offset { word += 1 }
        pacer?.go(to: word, resting: seconds)
        let wasOn = keepsScreenOn
        phase = .running
        if !wasOn { onActiveChange?(true) }
        tick()
    }

    /// Moves on by the time since the last tick, as long as the reader could see the page.
    private func movePacer() {
        let now = now()
        // A tick that comes late (the app was away) isn't time spent reading.
        let passed = min(0.5, now.timeIntervalSince(lastStep ?? now))
        lastStep = now
        guard phase == .running, let pages, pages.canMoveForNarration, !isBookClosed(),
              let place = narration(at: now), pages.narrationDistance(to: place) == .onScreen else { return }
        guard now.timeIntervalSince(lastTouched) < Self.untouchedLimit else {
            pause()
            asksStillReading = true
            return
        }
        guard let from = pacer?.word, let read = pacer?.advance(by: passed) else { return }
        // One tick can finish the page and step over a short word at the top of the next one (a
        // chapter's number, "I"): that word is still to be read, once the page has turned.
        if read.words > 1, let first = (from + 1 ..< from + read.words).first(where: { word in
            position(of: word).map { pages.narrationDistance(to: $0) != .onScreen } ?? false
        }) {
            pacer?.go(to: first, resting: 0)
        }
        if training.read(seconds: read.seconds, words: read.words) { setPace(wordsPerMinute + ReadingPacer.step) }
    }

    /// The reader did something, so they're there.
    private func touched() {
        lastTouched = now()
        asksStillReading = false
    }

    /// The reader picked a speed themselves.
    func choosePace(_ wordsPerMinute: Int) {
        lastTouched = now()
        setPace(wordsPerMinute)
    }

    private func setPace(_ wordsPerMinute: Int) {
        self.wordsPerMinute = ReadingPacer.clamp(wordsPerMinute)
        defaults.set(self.wordsPerMinute, forKey: Self.wordsPerMinuteKey)
        pacer?.setSpeed(self.wordsPerMinute)
    }

    func setSpeedsUp(_ isOn: Bool) { changeTraining { $0.speedsUp = isOn } }

    private func changeTraining(_ change: (inout SpeedTraining) -> Void) {
        change(&training)
        if let data = try? JSONEncoder().encode(training) { defaults.set(data, forKey: Self.trainingKey) }
    }

    // MARK: - Listening

    private func startListening() {
        cannotHear = false
        guard let book, let ear = book.makeEar() else {
            cannotHear = true
            phase = .stopped("Listening isn't available on this device.")
            return
        }
        phase = .starting
        self.ear = ear
        let token = run
        ear.onEvent = { [weak self] event in
            guard let self, token == run else { return }
            handle(event)
        }
        ear.start()
        Task {
            let words = await book.words()
            guard token == run else { return }
            matcher = NarrationMatcher(book: words)
            follower = NarrationFollower(book: words)
            followsSince = now()
            updateHint()
            find()
        }
    }

    private func handle(_ event: NarrationEarEvent) {
        switch event {
        case .started:
            if phase == .starting { phase = .finding }
            // They may have left while iOS was asking: the wait starts with the sharing.
            if awaySince != nil { awaySince = now() }
        case .heard(let text, let isFinal, let spokenAt):
            if !SpokenText.words(in: text).isEmpty {
                notePause()
                lastSpoke = now()
            }
            if isFinal { heard.settle(text) } else { heard.guess(text) }
            if heard.total > 0, !hasHeardWords { hasHeardWords = true }
            find(spokenAt: spokenAt)
        case .ended(let reason):
            listeningEnded(reason)
        case .unavailable(let reason):
            cannotHear = true
            listeningEnded(reason)
        }
    }

    private func listeningEnded(_ reason: String?) {
        endWork()
        phase = reason.map(Phase.stopped) ?? .off
        onActiveChange?(false)
    }

    /// Looks for what was heard last in the book.
    private func find(spokenAt: TimeInterval? = nil) {
        guard matcher != nil, phase != .starting else { return }
        let moved = matcher?.hear(heard) ?? false
        guard let matcher else { return }
        let phase: Phase = matcher.place == nil || matcher.isLost ? .finding : .running
        if phase != self.phase { self.phase = phase }
        guard moved, let newest = matcher.newest else { return }
        lastFollowed = now()
        hearSound()
        let at = spokenAt ?? (follower?.seconds ?? 0) - Self.usualLateness
        if let tag = matcher.lastTag { follower?.hear(tag: tag.words, wasSaid: tag.wasSaid) }
        follower?.hear(word: newest, at: at)
        tick()
    }

    /// Goes over what the ear heard since the last time.
    private func hearSound() {
        guard let ear, let heard = follower?.seconds else { return }
        if let sound = ear.newSound() {
            for frame in sound { follower?.hear(frame) }
        } else {
            let passed = now().timeIntervalSince(followsSince) - heard
            for _ in 0 ..< max(0, Int(passed / VoiceFrame.seconds)) { follower?.hear(nil) }
        }
    }

    /// Between ticks: the glow moves as soon as the next word starts.
    private func followVoice() {
        guard version == .listen, phase == .running, let before = follower?.shown else { return }
        hearSound()
        if wordSpoken() != before { tick() }
    }

    /// Milliseconds. A thirtieth of a second late can't be seen; a tenth can.
    private static let listensEvery = 33
    /// The glow takes a moment to slide to the next word, so it sets off a little early.
    private static let slidesFor: TimeInterval = 0.03
    /// How long after a word is said speech-to-text says so, when it doesn't say.
    private static let usualLateness: TimeInterval = 0.6

    /// The page on screen settles which of two passages alike is meant.
    private func updateHint() {
        guard let matcher, let here = pages?.currentPosition else { return }
        self.matcher?.hint = matcher.book.word(chapter: here.index, offset: here.offset)
    }

    // MARK: - Keeping the page with it

    /// Where the narration is.
    private func narration(at now: Date) -> Position? {
        switch version {
        case .follow:
            guard let clock, let progress, phase == .running || phase == .paused else { return nil }
            return progress.position(atCharacter: Int(clock.character(at: now)))
        case .listen:
            guard phase == .running, let matcher, let word = wordSpoken() else { return nil }
            return matcher.book.place(of: word).map { Position(index: $0.chapter, offset: $0.offset) }
        case .pace:
            guard let pacer, phase == .running || phase == .paused else { return nil }
            return position(of: pacer.word)
        }
    }

    private func position(of word: Int) -> Position? {
        pacer?.book.place(of: word).map { Position(index: $0.chapter, offset: $0.offset) }
    }

    /// The word the reader is hearing now, while listening.
    private func wordSpoken() -> Int? {
        follower?.word(ago: (ear?.soundDelay ?? 0) + glowDelay - Self.slidesFor)
    }

    /// Moves the page and the mark to where the narration is now. Runs ten times a second.
    func tick() {
        guard isActive else { return }
        if version == .listen { hearSound() }
        if let reason = reasonToEnd(now()) {
            // Whatever was being said since the book was last heard wasn't the book.
            if let lastFollowed, now() > lastFollowed {
                lastSpoke = nil
                pauses.removeAll { $0.start >= lastFollowed }
                pauses.append(DateInterval(start: lastFollowed, end: now()))
            }
            endWork()
            phase = .stopped(reason)
            onActiveChange?(false)
            return
        }
        if version == .follow {
            watchPlayback()
            if let clock, let progress, phase == .running, clock.character(at: now()) >= Double(progress.total) {
                stop()
                return
            }
        }
        if version == .pace {
            movePacer()
            if pacer?.isAtEnd == true {
                stop()
                return
            }
        }
        guard let position = narration(at: now()) else {
            mark(nil)
            return
        }
        narrated = (position, now())
        if version != .pace, phase == .running { onNarrated?(position) }
        if isPageClosed {
            onNarratedWithoutPage?(position)
            return
        }
        guard let pages, !isBookClosed(), pages.canMoveForNarration else { return }
        let distance = pages.narrationDistance(to: position)
        if distance == .onScreen {
            // Only when it changes: setting it redraws the reader's controls.
            if isLookingAway { isLookingAway = false }
            mark(position)
            return
        }
        mark(nil)
        guard phase == .running, !isLookingAway else { return }
        pacer?.rest(for: Self.nextPage)
        switch distance {
        case .onScreen, .unknown: break
        case .turns(let turns): pages.turnForNarration(forward: turns > 0)
        case .far: pages.goForNarration(to: position)
        }
    }

    private func mark(_ position: Position?) {
        pages?.markNarration(at: position, showsWord: highlightsWord, showsLine: highlightsLine)
    }

    /// The reader turned the page or jumped themselves.
    func readerMoved() {
        guard isActive else { return }
        if version == .pace {
            // There's no narrator to go back to: it goes where the reader went.
            guard pacer != nil, let place = narration(at: now()), let pages, let here = pages.pageStart else { return }
            touched()
            guard pages.narrationDistance(to: place) != .onScreen else { return }
            let isPaused = phase == .paused
            read(from: here, isPageTop: true, resting: Self.settlingIn)
            if isPaused { pause() }
            return
        }
        updateHint()
        guard let narrated, phase == .running || phase == .paused || phase == .finding else { return }
        isLookingAway = pages?.narrationDistance(to: narrated.position) != .onScreen
    }

    func backToNarration() {
        isLookingAway = false
        guard let narrated, let pages, pages.canMoveForNarration else { return }
        switch pages.narrationDistance(to: narrated.position) {
        case .onScreen: break
        case .turns(let turns) where abs(turns) == 1: pages.turnForNarration(forward: turns > 0)
        default: pages.goForNarration(to: narrated.position)
        }
    }

    // MARK: - Remembered times

    private var paceKey: String? { book.map { "readAlong.pace.\($0.key)" } }

    private func remembered(characters: Int) -> NarrationPace? {
        guard let paceKey, let data = defaults.data(forKey: paceKey),
              let pace = try? JSONDecoder().decode(NarrationPace.self, from: data), pace.characters == max(1, characters) else { return nil }
        return pace
    }

    private func remember(_ pace: NarrationPace?) {
        guard let pace, let paceKey, let data = try? JSONEncoder().encode(pace) else { return }
        defaults.set(data, forKey: paceKey)
    }
}

extension BookProgress {
    /// The place this many characters into the book.
    func position(atCharacter character: Int) -> Position {
        guard total > 0, !chapterLengths.isEmpty else { return Position(index: 0, offset: 0) }
        let wanted = min(max(0, character), total)
        var index = 0
        for i in chapterLengths.indices where chapterLengths[i] > 0 && chapterStart(i) <= wanted { index = i }
        return Position(index: index, offset: min(wanted - chapterStart(index), chapterLengths[index]))
    }
}
