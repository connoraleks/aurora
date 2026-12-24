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
    /// The start of what's on screen.
    var currentPosition: Position? { get }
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
    /// Seconds of speech heard so far (`VoiceClock`), when it can tell.
    var voiceSeconds: TimeInterval? { get }
    /// How long after this the reader hears it: wireless headphones take a moment.
    var soundDelay: TimeInterval { get }
    func start()
    func stop()
}

extension NarrationEar {
    var voiceSeconds: TimeInterval? { nil }
    var soundDelay: TimeInterval { 0 }
}

enum NarrationEarEvent: Equatable {
    /// Sound is coming in.
    case started
    /// Words heard: a guess at the sentence under way, or the settled text, and when the last
    /// of them was said (on the clock of `voiceSeconds`), when that's known.
    case heard(String, isFinal: Bool, spokenAt: TimeInterval? = nil)
    /// It ended by itself, with why (nil when the reader called it off).
    case ended(String?)
}

/// Keeps the pages with an audiobook playing in another app, in one of two ways: listening
/// to it through screen sharing, or counting on from the line the reader taps.
///
/// It only ever moves the page the way the reader would. When the reader turns or jumps
/// somewhere else themselves the page is theirs, until the narration gets to what they're
/// looking at or they ask to go back to it.
@MainActor
@Observable
final class ReadAlong {
    enum Version: String, CaseIterable, Identifiable {
        case listen, follow
        var id: String { rawValue }
        var label: String { self == .listen ? "Listening" : "Follow along" }
    }

    enum Phase: Equatable {
        case off
        /// Follow along: waiting for the reader to tap the line they hear.
        case needsLine
        /// Listening: getting speech-to-text ready, and iOS asking about sharing.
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
    /// The reader has seen what sharing covers (`SharingExplainer`), which comes before iOS asks.
    private(set) var knowsAboutSharing: Bool

    @ObservationIgnored weak var pages: NarrationPages?
    @ObservationIgnored var book: Book?
    /// The book is closed on its cover (book mode).
    @ObservationIgnored var isBookClosed: () -> Bool = { false }
    /// Reading along started or ended: the screen stays awake while it's on.
    @ObservationIgnored var onActiveChange: ((Bool) -> Void)?
    /// Whether another app is playing sound (the only thing iOS says about it).
    @ObservationIgnored var isAudioPlaying: () -> Bool = { false }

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
    @ObservationIgnored private var glide = NarrationGlide()

    /// Where the narration was last known to be, and when: switching versions carries on from it.
    @ObservationIgnored private var narrated: (position: Position, at: Date)?
    /// Known longer ago than this, the narration could be anywhere: ask for the line again.
    private static let carryOver: TimeInterval = 30

    private static let versionKey = "readAlong.version"
    private static let speedKey = "readAlong.speed"
    private static let highlightsWordKey = "readAlong.highlightsWord"
    private static let highlightsLineKey = "readAlong.highlightsLine"
    private static let glowDelayKey = "readAlong.glowDelay"
    private static let knowsAboutSharingKey = "readAlong.knowsAboutSharing"
    static let glowDelays: ClosedRange<Double> = -1 ... 1

    init(canListen: Bool, defaults: UserDefaults = .standard, ticksItself: Bool = true, now: @escaping () -> Date = Date.init) {
        self.canListen = canListen
        self.defaults = defaults
        self.ticksItself = ticksItself
        self.now = now
        version = canListen ? Self.savedVersion(defaults) : .follow
        knowsAboutSharing = defaults.bool(forKey: Self.knowsAboutSharingKey)
        let savedSpeed = defaults.double(forKey: Self.speedKey)
        speed = savedSpeed > 0 ? NarrationClock.clamp(savedSpeed) : 1
        highlightsWord = defaults.object(forKey: Self.highlightsWordKey) as? Bool ?? true
        highlightsLine = defaults.bool(forKey: Self.highlightsLineKey)
        glowDelay = Self.clamp(glowDelay: defaults.double(forKey: Self.glowDelayKey))
    }

    private static func savedVersion(_ defaults: UserDefaults) -> Version {
        defaults.string(forKey: versionKey).flatMap(Version.init) ?? .listen
    }

    var isActive: Bool {
        switch phase {
        case .off, .stopped: false
        default: true
        }
    }

    var saysWhatToDo: Bool {
        switch phase {
        case .off: false
        case .running, .paused: isLookingAway
        case .needsLine, .starting, .finding, .stopped: true
        }
    }

    /// Taps on the text pick the line being heard.
    var takesLineTaps: Bool { version == .follow && isActive }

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
        }
        if isActive != wasActive { onActiveChange?(isActive) }
        guard ticksItself, isActive else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                tick()
            }
        }
    }

    /// The other version; while reading along it takes over from the same place.
    func choose(_ version: Version) {
        guard version != self.version, version == .follow || canListen else { return }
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
            if !isActive { version = Self.savedVersion(defaults) }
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
        run += 1
        ticker?.cancel()
        ticker = nil
        remember(clock?.pace)
        clock = nil
        waitingLine = nil
        watch = PlaybackWatch()
        lastWatched = nil
        pausedByAudio = false
        ear?.onEvent = nil
        ear?.stop()
        ear = nil
        matcher = nil
        glide = NarrationGlide()
        heard = HeardWords()
        mark(nil)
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
        guard phase == .running, version == .follow else { return }
        clock?.pause(at: now())
        pausedByAudio = false
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        clock?.resume(at: now())
        pausedByAudio = false
        // Playing again means reading with it again, wherever the reader had wandered.
        isLookingAway = false
        phase = .running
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

    // MARK: - Listening

    private func startListening() {
        guard let book, let ear = book.makeEar() else {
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
            updateHint()
            find()
        }
    }

    private func handle(_ event: NarrationEarEvent) {
        switch event {
        case .started:
            if phase == .starting { phase = .finding }
        case .heard(let text, let isFinal, let spokenAt):
            if isFinal { heard.settle(text) } else { heard.guess(text) }
            if heard.total > 0, !hasHeardWords { hasHeardWords = true }
            find(spokenAt: spokenAt)
        case .ended(let reason):
            endWork()
            phase = reason.map(Phase.stopped) ?? .off
            onActiveChange?(false)
        }
    }

    /// Looks for what was heard last in the book.
    private func find(spokenAt: TimeInterval? = nil) {
        guard matcher != nil, phase != .starting else { return }
        let moved = matcher?.hear(heard) ?? false
        guard let matcher else { return }
        let phase: Phase = matcher.place == nil || matcher.isLost ? .finding : .running
        if phase != self.phase { self.phase = phase }
        guard moved, let newest = matcher.newest else { return }
        glide.hear(letter: matcher.book.letters(before: newest + 1), at: spokenAt ?? voiceNow - Self.usualLateness)
        tick()
    }

    /// The ear's own clock, or failing that the time of day.
    private var voiceNow: TimeInterval { ear?.voiceSeconds ?? now().timeIntervalSinceReferenceDate }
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
            guard phase == .running, let matcher, let word = wordSpoken(in: matcher.book) else { return nil }
            return matcher.book.place(of: word).map { Position(index: $0.chapter, offset: $0.offset) }
        }
    }

    /// The word the reader is hearing now, while listening.
    private func wordSpoken(in book: BookWords) -> Int? {
        // By the voice's own clock a pause takes no time, so it's safe to carry on for longer.
        let patience = ear?.voiceSeconds == nil ? 1.4 : 4
        let time = voiceNow - (ear?.soundDelay ?? 0) - glowDelay
        return glide.letter(at: time, patience: patience).flatMap(book.word(atLetter:))
    }

    /// Moves the page and the mark to where the narration is now. Runs ten times a second,
    /// so the glow keeps up with the words.
    func tick() {
        guard isActive else { return }
        if version == .follow {
            watchPlayback()
            if let clock, let progress, phase == .running, clock.character(at: now()) >= Double(progress.total) {
                stop()
                return
            }
        }
        guard let position = narration(at: now()) else {
            mark(nil)
            return
        }
        narrated = (position, now())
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
