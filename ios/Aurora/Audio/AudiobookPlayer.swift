import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Plays the audiobooks on this phone. One for the whole app, because the audio keeps
/// going when its screen closes, the app goes to the background or the phone locks: the
/// player screen, the bar above the tabs and the lock screen all drive this one.
///
/// It saves the listener's place on the file, logs it to their shelf like the book
/// reader does (same forward-only rules, as an audiobook with the time), counts the
/// sitting, and tells friends they're reading now while it plays.
@MainActor
@Observable
final class AudiobookPlayer {
    static let shared = AudiobookPlayer()

    static let skipBackSeconds = 15.0
    static let skipForwardSeconds = 30.0

    // MARK: What the screens show

    /// The audiobook that is loaded. Nil when nothing is.
    private(set) var bookId: UUID?
    private(set) var title = ""
    private(set) var author: String?
    private(set) var chapters: [AudioMark] = []
    /// The whole book, in seconds.
    private(set) var duration: Double = 0
    /// Where the audio is, in seconds from the start of the book.
    private(set) var position: Double = 0 {
        didSet {
            // Kept beside the position so screens that only show the chapter (the bar above
            // the tabs) redraw when it changes, not on every tick of the clock.
            let index = AudioMarks.index(at: position, in: chapters)
            if index != chapterIndex { chapterIndex = index }
        }
    }
    /// The chapter playing. Nil when the book has no chapters.
    private(set) var chapterIndex: Int?
    private(set) var isPlaying = false
    private(set) var speed: Double
    private(set) var sleepTimer: SleepTimer = .off
    /// Seconds of listening until the sleep timer stops it.
    private(set) var sleepRemaining: Double?
    /// After a jump: where the listener came from, for "Back to 1:02:03".
    private(set) var jumpBack: Double?
    /// Skipped far from their place and not listening there yet, so their place hasn't moved.
    private(set) var isAwayFromPlace = false
    /// Why the book can't play, in the listener's words.
    private(set) var failure: String?
    /// A clubmate's audiobook is on its way to being open.
    private(set) var isOpening = false

    // MARK: Inside

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var library: LibraryStore?
    @ObservationIgnored private var sessions: SessionLog?
    @ObservationIgnored private var api: AuroraAPI?
    @ObservationIgnored private var syncer: ProgressSyncer?

    @ObservationIgnored private var timeline = AudioTimeline(tracks: [])
    @ObservationIgnored private var trackIndex = 0
    @ObservationIgnored private var place = AudioPlace(total: 1)
    @ObservationIgnored private var guardian = ListeningGuard()
    /// The listener's place: what is saved and logged. It follows `position` unless they've skipped away.
    @ObservationIgnored private var placeSeconds: Double = 0
    @ObservationIgnored private var placePercent: Double = 0

    @ObservationIgnored private var seekTicket = 0
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var itemStatus: NSKeyValueObservation?
    @ObservationIgnored private var itemEnded: NSObjectProtocol?
    /// The twice-a-second clock. AVPlayer only promises to keep calling while this is held.
    @ObservationIgnored private var clock: Any?
    @ObservationIgnored private var preparing: Task<Void, Never>?
    /// The copy this needs of a book that is shared in a club, for as long as it is open.
    @ObservationIgnored private var copy: OpenCopy?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var lettingGo: Task<Void, Never>?
    @ObservationIgnored private var remote: RemoteAudio?
    /// Paused this long, a copy is free for somebody else. Playing takes one again.
    private static let keepsCopy = Duration.seconds(5 * 60)

    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private var lastPresence = Date.distantPast
    @ObservationIgnored private var pausedAt: Date?
    /// Pick up a little earlier on the next play (cleared by any move the listener makes).
    @ObservationIgnored private var rewindOnPlay = false
    @ObservationIgnored private var heardSinceJump: Double = 0
    @ObservationIgnored private var sleepChapterEnd: Double?
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var shownChapter: Int?
    @ObservationIgnored private var artwork: MPMediaItemArtwork?
    /// The player screen is showing (the finish moment waits for it to close).
    @ObservationIgnored private var screensShowing = 0

    @ObservationIgnored private var reading: ReadingSession?
    @ObservationIgnored private var lastActivity = Date()
    private static let sessionIdleGap: TimeInterval = 10 * 60
    private static let speedKey = "audiobook.speed"
    private static let saveEvery: TimeInterval = 10

    private init() {
        let saved = UserDefaults.standard.double(forKey: Self.speedKey)
        speed = saved > 0 ? PlaybackSpeed.clamp(saved) : 1
        clock = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        wireRemoteCommands()
        watchAudioSession()
    }

    /// Hands the player what it saves to. Called once, when the app starts.
    func connect(library: LibraryStore, sessions: SessionLog, api: AuroraAPI) {
        self.library = library
        self.sessions = sessions
        self.api = api
    }

    // MARK: - What's playing

    var hasBook: Bool { bookId != nil }

    var book: LocalBook? { bookId.flatMap { library?.book(id: $0) } }

    var isLinked: Bool { book?.isLinked ?? false }

    var chapterTitle: String? {
        chapterIndex.flatMap { chapters.indices.contains($0) ? chapters[$0].title : nil }
    }

    /// The chapter playing, as seconds from the start of the book; the whole book without chapters.
    var chapterRange: ClosedRange<Double> {
        guard let index = chapterIndex else { return 0 ... max(0, duration) }
        return AudioMarks.range(of: index, in: chapters, total: duration)
    }

    /// 0–100 of the whole book, where the audio is now.
    var percent: Double { place.percent(at: position) }

    /// The same for any second of the audio, not rounded.
    func exactPercent(at seconds: Double) -> Double { place.exactPercent(at: seconds) }

    /// Whether chapters line this audiobook up with the book's text (else it goes by time).
    var followsChapters: Bool { place.followsChapters }

    /// Listening time left in the book at this speed.
    var timeLeft: Double { max(0, duration - position) / max(0.1, speed) }

    /// Their place could be set here: they've skipped away, or are behind what was logged.
    var offersSetPlace: Bool {
        guard let book, book.isLinked else { return false }
        return isAwayFromPlace || percent < (book.lastSyncedPercent ?? 0) - 1
    }

    // MARK: - Opening and closing

    /// Loads an audiobook (keeping what's loaded if it's the same one) and starts it when asked.
    func open(_ book: LocalBook, play wantsPlay: Bool) {
        guard let library else { return }
        if bookId == book.id {
            if wantsPlay, !isPlaying { play() }
            return
        }
        stop()
        guard let fresh = library.book(id: book.id) else {
            failure = AudiobookImportError.unreadable.localizedDescription
            return
        }
        bookId = fresh.id
        title = fresh.title
        withCopy { $0.load(play: wantsPlay) }
    }

    /// Does `work` once the book has its copy, at once for one that needs none.
    private func withCopy(_ work: @escaping (AudiobookPlayer) -> Void) {
        lettingGo?.cancel()
        waiting?.cancel()
        guard let id = bookId, let book, let copy = BookPlaces.shared.lending.copy(for: book) else {
            isOpening = false
            return work(self)
        }
        self.copy = copy
        copy.claim(.player) { [weak self] in self?.copyClosed() }
        guard copy.isWaiting else {
            isOpening = false
            return work(self)
        }
        isOpening = true
        waiting = Task { [weak self] in
            let isOpen = await copy.isReady()
            guard let self, !Task.isCancelled, self.bookId == id else { return }
            self.isOpening = false
            if isOpen { work(self) } else { self.failed(copy.closedWords ?? AudiobookImportError.unreadable.localizedDescription) }
        }
    }

    /// Its owner opened it, or the connection was gone for too long.
    private func copyClosed() {
        guard bookId != nil, let words = copy?.closedWords else { return }
        pause()
        waiting?.cancel()
        isOpening = false
        dropItem()
        copy = nil
        failed(words)
    }

    /// A while after it was paused, unless it plays again.
    private func letGoLater() {
        guard copy != nil else { return }
        lettingGo?.cancel()
        lettingGo = Task { [weak self] in
            try? await Task.sleep(for: Self.keepsCopy)
            guard let self, !Task.isCancelled, !self.isPlaying else { return }
            self.dropItem()
            self.copy?.release(.player)
            self.copy = nil
        }
    }

    /// Somebody else has a part in this book, so playing it takes a copy.
    private var isShared: Bool { book.flatMap { BookPlaces.shared.lending.copy(for: $0) } != nil }

    private func dropItem() {
        clearItemWatch()
        player.replaceCurrentItem(with: nil)
        remote = nil
        isSeeking = false
    }

    private func load(play wantsPlay: Bool) {
        guard let library, let fresh = book, let audio = fresh.audio, !audio.tracks.isEmpty else {
            failed(AudiobookImportError.unreadable.localizedDescription)
            return
        }
        author = fresh.authors.isEmpty ? nil : fresh.authors.joined(separator: ", ")
        chapters = AudioMarks.named(audio.chapters)
        timeline = AudioTimeline(tracks: audio.tracks)
        duration = timeline.total
        place = audio.map ?? AudioPlace(total: duration)
        position = min(max(0, audio.position), duration)
        placeSeconds = position
        placePercent = place.percent(at: position)
        guardian = ListeningGuard()
        isAwayFromPlace = false
        jumpBack = nil
        failure = nil
        pausedAt = audio.lastPlayedAt
        rewindOnPlay = audio.lastPlayedAt != nil
        shownChapter = nil
        syncer = api.map { ProgressSyncer(api: $0, library: library, bookId: fresh.id) }
        artwork = library.coverImage(for: fresh).map(Self.makeArtwork)
        library.update(fresh.id) { $0.lastOpenedAt = Date() }

        let spot = timeline.locate(position)
        setItem(track: spot.track)
        seekPlayer(to: spot.offset)
        setRemoteCommands(enabled: true)
        updateNowPlaying()

        // The book's chapter lists line the audio up with the text. A place waiting from the
        // other format needs them first; otherwise playing doesn't wait.
        let id = fresh.id
        if fresh.pendingShelfPercent != nil {
            preparing = Task { [weak self] in
                await self?.refreshPlaceMap(for: id, timeout: 2.5)
                guard let self, !Task.isCancelled, self.bookId == id else { return }
                self.applyWaitingPlace()
                if wantsPlay { self.play() }
            }
        } else {
            if wantsPlay { play() } else { letGoLater() }
            preparing = Task { [weak self] in await self?.refreshPlaceMap(for: id, timeout: 20) }
        }
    }

    /// Stops and puts the audiobook away (the bar above the tabs goes too).
    func stop() {
        preparing?.cancel()
        preparing = nil
        waiting?.cancel()
        isOpening = false
        guard bookId != nil else { return }
        pause()
        endSession()
        dropItem()
        lettingGo?.cancel()
        copy?.release(.player)
        copy = nil
        bookId = nil
        chapters = []
        duration = 0
        position = 0
        sleepTimer = .off
        sleepRemaining = nil
        sleepChapterEnd = nil
        jumpBack = nil
        isAwayFromPlace = false
        failure = nil
        syncer = nil
        artwork = nil
        setRemoteCommands(enabled: false)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The file is being removed from this phone.
    func bookRemoved(_ id: UUID) {
        if bookId == id { stop() }
    }

    /// The player screen came or went. A book finished while it shows gets its finish
    /// moment once it closes; finished from the bar or the lock screen, once the app is in front.
    func screenAppeared() { screensShowing += 1 }

    func screenDisappeared() {
        screensShowing = max(0, screensShowing - 1)
        if screensShowing == 0 { FinishMoment.shared.readerClosed() }
    }

    // MARK: - Playing

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard bookId != nil, !isPlaying, !isOpening else { return }
        // It never got as far as its file.
        if duration == 0, failure != nil {
            failure = nil
            return withCopy { $0.load(play: true) }
        }
        withCopy { $0.start() }
    }

    private func start() {
        if failure != nil || player.currentItem == nil {
            // Try the file again, or go back to it.
            failure = nil
            let spot = timeline.locate(position)
            setItem(track: spot.track)
            seekPlayer(to: spot.offset)
            guard failure == nil else { return }
        }
        applyWaitingPlace()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
        } catch {
            failure = "Audio couldn't start. Another app may be using it (a phone call, say)."
            return
        }
        if position >= duration - 0.5 {
            // Play at the very end starts the book over, without moving their place.
            jump(to: 0, offersBack: false)
        } else if rewindOnPlay, let pausedAt {
            let back = SmartRewind.seconds(pausedFor: Date().timeIntervalSince(pausedAt))
            if back > 0 { move(to: max(0, position - back)) }
        }
        rewindOnPlay = false
        player.volume = 1
        player.defaultRate = Float(speed)
        player.play()
        isPlaying = true
        lastTick = Date()
        touchSession(at: Date())
        pingPresence()
        updateNowPlaying()
    }

    func pause() {
        guard isPlaying else { return }
        player.pause()
        player.volume = 1
        isPlaying = false
        pausedAt = Date()
        rewindOnPlay = true
        readPosition()
        savePlace(force: true)
        if let current = reading { sessions?.upsert(current) }
        endPresence()
        updateNowPlaying()
        letGoLater()
    }

    func setSpeed(_ rate: Double) {
        speed = PlaybackSpeed.clamp(rate)
        UserDefaults.standard.set(speed, forKey: Self.speedKey)
        player.currentItem?.audioTimePitchAlgorithm = Self.pitchAlgorithm(for: speed)
        player.defaultRate = Float(speed)
        if isPlaying { player.rate = Float(speed) }
        updateNowPlaying()
    }

    // MARK: - Moving

    /// The 15 and 30 second buttons. Small steps, so no way back is offered.
    func skip(by seconds: Double) {
        guard bookId != nil else { return }
        rewindOnPlay = false
        jump(to: position + seconds, offersBack: false)
    }

    /// The slider or the chapter list.
    func seek(to seconds: Double) {
        guard bookId != nil else { return }
        rewindOnPlay = false
        jump(to: seconds, offersBack: true)
    }

    func goToChapter(_ index: Int) {
        guard chapters.indices.contains(index) else { return }
        seek(to: chapters[index].start)
    }

    func nextChapter() {
        guard let index = chapterIndex, index + 1 < chapters.count else {
            skip(by: Self.skipForwardSeconds)
            return
        }
        goToChapter(index + 1)
    }

    /// Back to the start of this chapter, or to the one before when it has only just begun.
    func previousChapter() {
        guard let index = chapterIndex else {
            skip(by: -Self.skipBackSeconds)
            return
        }
        let into = position - chapters[index].start
        goToChapter(into > 3 || index == 0 ? index : index - 1)
    }

    /// "Back to 1:02:03": returns to where the last jump started, and offers the jump's end instead.
    func goBack() {
        guard let back = jumpBack else { return }
        let here = position
        jump(to: back, offersBack: false)
        jumpBack = here
        heardSinceJump = 0
    }

    func dismissJumpBack() {
        jumpBack = nil
    }

    /// "Set my place here": logs this spot even when it's behind what was logged, or far
    /// from where they were, so they can move their progress (and spoiler gate) on purpose.
    func setPlaceHere() async throws {
        guard let bookId else { return }
        readPosition()
        guardian = ListeningGuard()
        isAwayFromPlace = false
        jumpBack = nil
        placeSeconds = position
        placePercent = place.percent(at: position)
        storePlace()
        try await syncer?.setPlace()
        library?.handOver(from: bookId)
    }

    private func jump(to seconds: Double, offersBack: Bool) {
        let from = position
        // Not onto the very end, where there is nothing left to play.
        let target = min(max(0, seconds), max(0, duration - 1))
        move(to: target)
        if offersBack, abs(target - from) > 60 {
            jumpBack = from
            heardSinceJump = 0
        }
        let near = guardian.jumped(to: place.percent(at: target), place: placePercent)
        isAwayFromPlace = guardian.isSkipping
        if near {
            placeSeconds = target
            placePercent = place.percent(at: target)
            savePlace(force: !isPlaying)
        }
        if case .endOfChapter = sleepTimer { sleepChapterEnd = chapterRange.upperBound }
    }

    /// Moves the audio, across files when it has to.
    private func move(to seconds: Double) {
        let target = min(max(0, seconds), duration)
        let spot = timeline.locate(target)
        position = target
        // A copy that was let go meanwhile is only asked for again by playing.
        if copy != nil || !isShared {
            if spot.track != trackIndex || player.currentItem == nil { setItem(track: spot.track) }
            seekPlayer(to: spot.offset)
        }
        updateNowPlaying()
    }

    private func seekPlayer(to offset: Double) {
        seekTicket += 1
        let ticket = seekTicket
        isSeeking = true
        player.seek(to: CMTime(seconds: offset, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.seekTicket == ticket else { return }
                self.isSeeking = false
            }
        }
    }

    // MARK: - Sleep timer

    func setSleepTimer(_ timer: SleepTimer) {
        sleepTimer = timer
        player.volume = 1
        switch timer {
        case .off:
            sleepRemaining = nil
            sleepChapterEnd = nil
        case .minutes(let minutes):
            sleepRemaining = Double(minutes) * 60
            sleepChapterEnd = nil
        case .endOfChapter:
            sleepChapterEnd = chapterRange.upperBound
            sleepRemaining = max(0, chapterRange.upperBound - position) / max(0.1, speed)
        }
    }

    private func runSleepTimer(wall: TimeInterval) {
        switch sleepTimer {
        case .off:
            return
        case .minutes:
            guard let left = sleepRemaining else { return }
            let remaining = left - wall
            if remaining <= 0 {
                sleepTimerEnded()
            } else {
                sleepRemaining = remaining
                player.volume = SleepTimer.volume(remaining: remaining)
            }
        case .endOfChapter:
            guard let end = sleepChapterEnd else { return }
            sleepRemaining = max(0, end - position) / max(0.1, speed)
            if position >= end - 0.3 { sleepTimerEnded() }
        }
    }

    private func sleepTimerEnded() {
        sleepTimer = .off
        sleepRemaining = nil
        sleepChapterEnd = nil
        pause()
    }

    // MARK: - The clock

    private func tick(_ seconds: Double) {
        guard bookId != nil, !isSeeking, seconds.isFinite else { return }
        let now = timeline.time(track: trackIndex, offset: seconds)
        let heard = now - position
        position = now
        guard isPlaying else { return }

        let date = Date()
        let wall = min(2, max(0, date.timeIntervalSince(lastTick)))
        lastTick = date

        if heard > 0, heard < 5 { listened(heard) }
        touchSession(at: date)
        runSleepTimer(wall: wall)
        if date.timeIntervalSince(lastPresence) >= ReadingNow.heartbeatSeconds { pingPresence() }
        if chapterIndex != shownChapter { updateNowPlaying() }
    }

    private func listened(_ seconds: Double) {
        let percent = place.percent(at: position)
        let counts = guardian.heard(seconds, at: percent, place: placePercent)
        if isAwayFromPlace != guardian.isSkipping { isAwayFromPlace = guardian.isSkipping }
        if jumpBack != nil {
            heardSinceJump += seconds
            if heardSinceJump >= 60 { jumpBack = nil }
        }
        guard counts else { return }
        // What was heard, and the real time that took, for the listener's own pages an hour.
        syncer?.read(percent: place.exactPercent(at: position) - place.exactPercent(at: position - seconds), seconds: seconds / speed, listening: true, speed: speed)
        placeSeconds = position
        placePercent = percent
        savePlace(force: false)
    }

    /// The item reached its end: on to the next file, or the book is finished.
    private func trackEnded() {
        guard bookId != nil else { return }
        if trackIndex + 1 < timeline.starts.count {
            let wasPlaying = isPlaying
            setItem(track: trackIndex + 1)
            position = timeline.time(track: trackIndex, offset: 0)
            if wasPlaying {
                player.defaultRate = Float(speed)
                player.play()
            }
            updateNowPlaying()
            return
        }
        position = duration
        if !guardian.isSkipping {
            placeSeconds = duration
            placePercent = 100
        }
        player.volume = 1
        isPlaying = false
        pausedAt = nil
        rewindOnPlay = false
        sleepTimer = .off
        sleepRemaining = nil
        sleepChapterEnd = nil
        savePlace(force: true)
        endSession()
        endPresence()
        updateNowPlaying()
        letGoLater()
        // The log is on its way; the stamp lands once nothing covers it.
        Task { [weak self] in
            for _ in 0 ..< 5 {
                try? await Task.sleep(for: .seconds(2))
                guard let self, self.screensShowing == 0, UIApplication.shared.applicationState == .active else { return }
                FinishMoment.shared.readerClosed()
            }
        }
    }

    private func readPosition() {
        guard !isSeeking else { return }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite, player.currentItem != nil else { return }
        position = timeline.time(track: trackIndex, offset: seconds)
        if !guardian.isSkipping {
            placeSeconds = position
            placePercent = place.percent(at: position)
        }
    }

    // MARK: - Saving the place

    /// Writes the listener's place on the file and offers it to their shelf. While playing
    /// it's written every few seconds, not on every tick: each write redraws the library.
    private func savePlace(force: Bool) {
        guard let bookId else { return }
        guard force || Date().timeIntervalSince(lastSaved) >= Self.saveEvery else { return }
        storePlace()
        syncer?.positionChanged(force: force)
        // The EPUB of the same book opens here next time.
        if force { library?.handOver(from: bookId) }
    }

    private func storePlace() {
        guard let bookId else { return }
        lastSaved = Date()
        let seconds = placeSeconds
        let percent = placePercent
        let at = AudioMarks.index(at: seconds, in: chapters)
        let chapter = at.map { chapters[$0].title }
        let left = at.map { max(0, AudioMarks.range(of: $0, in: chapters, total: duration).upperBound - seconds) / max(0.1, speed) }
        library?.update(bookId) {
            $0.audio?.position = seconds
            $0.audio?.lastPlayedAt = Date()
            $0.percent = percent
            $0.chapter = chapter
            $0.chapterSecondsLeft = left
        }
    }

    /// Fetches the book's chapter lists and lines this file up with them.
    private func refreshPlaceMap(for id: UUID, timeout: TimeInterval) async {
        guard let api, let library, let book = library.book(id: id), let audio = book.audio, let auroraBookId = book.auroraBookId else { return }
        let fetch = Task { try? await api.chapterLists(bookId: auroraBookId).lists }
        let limit = Task {
            try? await Task.sleep(for: .seconds(timeout))
            fetch.cancel()
        }
        let lists = await fetch.value
        limit.cancel()
        guard let lists, bookId == id else { return }
        let map = AudioPlace.make(audio: audio, lists: lists)
        guard map != place else { return }
        place = map
        placePercent = map.percent(at: placeSeconds)
        let percent = placePercent
        library.update(id) {
            $0.audio?.map = map
            $0.percent = percent
        }
    }

    /// Progress logged another way (the EPUB of this book, a paper copy, another phone)
    /// that this file should pick up at: goes there once and offers the way back.
    private func applyWaitingPlace() {
        guard let bookId, let book = library?.book(id: bookId), let waiting = book.pendingShelfPercent else { return }
        library?.update(bookId) { $0.pendingShelfPercent = nil }
        let target = min(place.seconds(atPercent: waiting), max(0, duration - 1))
        guard abs(target - position) > 30 else { return }
        jumpBack = position
        heardSinceJump = 0
        rewindOnPlay = false
        move(to: target)
        guardian = ListeningGuard()
        isAwayFromPlace = false
        placeSeconds = target
        placePercent = place.percent(at: target)
        storePlace()
    }

    /// The book this file belongs to changed (linked, or unlinked).
    func linkChanged() {
        guard let bookId, let library else { return }
        syncer = api.map { ProgressSyncer(api: $0, library: library, bookId: bookId) }
        preparing?.cancel()
        preparing = Task { [weak self] in await self?.refreshPlaceMap(for: bookId, timeout: 20) }
    }

    // MARK: - Files

    private static func pitchAlgorithm(for speed: Double) -> AVAudioTimePitchAlgorithm {
        // Made for voices, up to twice as fast; past that only the spectral one keeps up.
        speed > 2 ? .spectral : .timeDomain
    }

    private func setItem(track: Int) {
        clearItemWatch()
        trackIndex = track
        remote = nil
        let files = book.flatMap { BookPlaces.shared.lending.remote($0) }?.files
        // Files on the phone never need to buffer.
        player.automaticallyWaitsToMinimizeStalling = files != nil
        if let files, files.indices.contains(track) {
            let audio = RemoteAudio(files[track])
            remote = audio
            let item = play(audio.asset) { [weak audio] in ErrorText.reason(audio?.problem ?? CloudProblem.notAnswering) }
            item.preferredForwardBufferDuration = 120
            return
        }
        guard let book, let url = library?.trackURL(for: book, track: track), FileManager.default.fileExists(atPath: url.path) else {
            player.replaceCurrentItem(with: nil)
            failed("This audiobook's file is missing from this \(DeviceName.casual). Remove it and import it again.")
            return
        }
        // Exact timing, as at import: chapters and the saved place are measured with it.
        play(AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])) { "This audiobook couldn't be played. The file may be damaged." }
    }

    /// - Parameter trouble: what to say when it can't be played.
    @discardableResult
    private func play(_ asset: AVURLAsset, trouble: @escaping @MainActor () -> String) -> AVPlayerItem {
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = Self.pitchAlgorithm(for: speed)
        itemEnded = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackEnded() }
        }
        itemStatus = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                self.failed(trouble())
            }
        }
        player.replaceCurrentItem(with: item)
        return item
    }

    private func clearItemWatch() {
        if let itemEnded { NotificationCenter.default.removeObserver(itemEnded) }
        itemEnded = nil
        itemStatus?.invalidate()
        itemStatus = nil
    }

    private func failed(_ message: String) {
        letGoLater()
        failure = message
        isSeeking = false
        if isPlaying {
            player.pause()
            isPlaying = false
            if let current = reading { sessions?.upsert(current) }
            endPresence()
        }
        updateNowPlaying()
    }

    // MARK: - Lock screen and headphones

    private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    /// The lock screen shows the chapter playing: its name, and a bar that is the chapter,
    /// not the whole book (a ten-hour bar can't be scrubbed with a thumb).
    private func updateNowPlaying() {
        guard bookId != nil else { return }
        let index = chapterIndex
        shownChapter = index
        let range = chapterRange
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapterTitle ?? title,
            MPMediaItemPropertyAlbumTitle: title,
            MPMediaItemPropertyMediaType: MPMediaType.audioBook.rawValue,
            MPMediaItemPropertyPlaybackDuration: range.upperBound - range.lowerBound,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: min(max(0, position - range.lowerBound), range.upperBound - range.lowerBound),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
        ]
        if let author { info[MPMediaItemPropertyArtist] = author }
        if let index {
            info[MPNowPlayingInfoPropertyChapterNumber] = index
            info[MPNowPlayingInfoPropertyChapterCount] = chapters.count
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private nonisolated func remote(_ action: @escaping @MainActor (AudiobookPlayer) -> Void) -> MPRemoteCommandHandlerStatus {
        Task { @MainActor in action(self) }
        return .success
    }

    private func wireRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [unowned self] _ in self.remote { $0.play() } }
        center.pauseCommand.addTarget { [unowned self] _ in self.remote { $0.pause() } }
        center.togglePlayPauseCommand.addTarget { [unowned self] _ in self.remote { $0.togglePlay() } }
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: Self.skipForwardSeconds)]
        center.skipForwardCommand.addTarget { [unowned self] event in
            let seconds = (event as? MPSkipIntervalCommandEvent)?.interval ?? Self.skipForwardSeconds
            return self.remote { $0.skip(by: seconds) }
        }
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: Self.skipBackSeconds)]
        center.skipBackwardCommand.addTarget { [unowned self] event in
            let seconds = (event as? MPSkipIntervalCommandEvent)?.interval ?? Self.skipBackSeconds
            return self.remote { $0.skip(by: -seconds) }
        }
        // Next and previous (a double or triple press on headphones) are chapters.
        center.nextTrackCommand.addTarget { [unowned self] _ in self.remote { $0.nextChapter() } }
        center.previousTrackCommand.addTarget { [unowned self] _ in self.remote { $0.previousChapter() } }
        // The lock screen's bar is the chapter playing.
        center.changePlaybackPositionCommand.addTarget { [unowned self] event in
            guard let time = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            return self.remote { $0.seek(to: $0.chapterRange.lowerBound + time) }
        }
        center.changePlaybackRateCommand.supportedPlaybackRates = PlaybackSpeed.choices.map { NSNumber(value: $0) }
        center.changePlaybackRateCommand.addTarget { [unowned self] event in
            guard let rate = (event as? MPChangePlaybackRateCommandEvent)?.playbackRate else { return .commandFailed }
            return self.remote { $0.setSpeed(Double(rate)) }
        }
        setRemoteCommands(enabled: false)
    }

    private func setRemoteCommands(enabled: Bool) {
        let center = MPRemoteCommandCenter.shared()
        for command in [
            center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
            center.skipForwardCommand, center.skipBackwardCommand,
            center.nextTrackCommand, center.previousTrackCommand,
            center.changePlaybackPositionCommand, center.changePlaybackRateCommand,
        ] {
            command.isEnabled = enabled
        }
    }

    /// A phone call or another app's audio pauses it, and it picks up again after when iOS
    /// says to. Headphones pulled out pause it. The app coming to the front lands a finish
    /// moment that was waiting.
    private func watchAudioSession() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated { self?.interrupted(type, shouldResume: options.contains(.shouldResume)) }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap { AVAudioSession.RouteChangeReason(rawValue: $0) }
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { self?.pause() }
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.audioWasReset() }
        }
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.screensShowing == 0 else { return }
                FinishMoment.shared.readerClosed()
            }
        }
    }

    private func interrupted(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began:
            resumeAfterInterruption = isPlaying
            pause()
        case .ended:
            if resumeAfterInterruption, shouldResume { play() }
            resumeAfterInterruption = false
        default:
            break
        }
    }

    private func audioWasReset() {
        guard bookId != nil, player.currentItem != nil else { return }
        pause()
        let spot = timeline.locate(position)
        setItem(track: spot.track)
        seekPlayer(to: spot.offset)
    }

    // MARK: - Reading now

    private var presenceBookId: UUID? { book?.auroraBookId }

    private func pingPresence() {
        lastPresence = Date()
        guard let api, let id = presenceBookId else { return }
        Task { try? await api.setReadingNow(bookId: id) }
    }

    private func endPresence() {
        guard let api, presenceBookId != nil else { return }
        Task { try? await api.setReadingNow(bookId: nil) }
    }

    // MARK: - Sittings

    private func touchSession(at now: Date) {
        guard let bookId else { return }
        if let current = reading, now.timeIntervalSince(lastActivity) > Self.sessionIdleGap || current.bookId != bookId {
            sessions?.upsert(current)
            reading = nil
        }
        lastActivity = now
        if var current = reading {
            current.endedAt = now
            current.endPercent = placePercent
            reading = current
        } else {
            reading = ReadingSession(id: UUID(), bookId: bookId, startedAt: now, endedAt: now, startPercent: placePercent, endPercent: placePercent)
        }
    }

    private func endSession() {
        guard let current = reading else { return }
        sessions?.upsert(current)
        reading = nil
    }
}
