import Foundation

// Keeping the glow on the word being spoken while listening. Speech-to-text only says which
// words it heard about once a second, and not when each was said. In between, the sound itself
// says a lot: vowels are loud and low, an "s" hisses, a "t" is a moment of quiet, and a comma
// is often a pause. The text says which of those come next, so the two together tell where in
// the text the voice is, syllable by syllable. Nothing of the sound is kept but how loud a few
// bands of it were over the last seconds.

// MARK: - The sound

/// A hundredth of a second of the narrator's voice: how loud it is, low to high.
struct VoiceFrame: Equatable {
    /// Each band's loudness (natural log) next to what's usual for this voice.
    var levels: SIMD8<Float>
    /// The same for what's there when nobody speaks: hiss, or music underneath.
    var floor: SIMD8<Float>

    static let seconds: TimeInterval = 0.01

    /// Nobody is speaking.
    var isQuiet: Bool {
        (0 ..< SpokenSound.bands).allSatisfy { levels[$0] < max(floor[$0] + 1.2, -2.4) }
    }
}

/// Turns sound into `VoiceFrame`s.
struct VoiceMeter {
    /// One band of the sound: a second-order band-pass filter.
    private struct Band {
        let gain, a1, a2: Double
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        var sum = 0.0

        init(hertz: Double, width: Double, sampleRate: Double) {
            let turn = 2 * Double.pi * min(hertz / sampleRate, 0.49)
            let alpha = sin(turn) / (2 * width)
            gain = alpha / (1 + alpha)
            a1 = -2 * cos(turn) / (1 + alpha)
            a2 = (1 - alpha) / (1 + alpha)
        }

        mutating func add(_ x: Double) {
            let y = gain * (x - x2) - a1 * y1 - a2 * y2
            (x2, x1, y2, y1) = (x1, x, y1, y)
            sum += y * y
        }
    }

    private var bands: [Band]
    private let samplesAFrame: Int
    private var count = 0
    private var sum = 0.0
    private var lastEnergy: [Double]?
    /// How loud the voice is lately, in all and by band, and for how many frames it was heard.
    private var usual = 0.0
    private var means: [Double]
    private var voiced = 0.0
    private var floors: [Double]?

    /// The voice's usual levels are those of about its last 15 seconds.
    private static let remembers = 1500.0

    init(sampleRate: Double) {
        bands = [(250, 1), (600, 1), (1300, 1.2), (2500, 1.2), (5000, 1)].map { Band(hertz: $0.0, width: $0.1, sampleRate: sampleRate) }
        means = bands.map { _ in 0 }
        samplesAFrame = max(1, Int((sampleRate * VoiceFrame.seconds).rounded()))
    }

    /// The next samples (-1 to 1): the frames they complete.
    mutating func add(_ samples: some Sequence<Float>) -> [VoiceFrame] {
        var frames: [VoiceFrame] = []
        for sample in samples {
            let x = Double(sample)
            for i in bands.indices { bands[i].add(x) }
            sum += x * x
            count += 1
            if count == samplesAFrame { frames.append(finish()) }
        }
        return frames
    }

    private mutating func finish() -> VoiceFrame {
        let energy = bands.map { $0.sum / Double(count) }
        let loudness = (sum / Double(count)).squareRoot()
        for i in bands.indices { bands[i].sum = 0 }
        count = 0
        sum = 0
        // Two frames together: one is shorter than a wave of a deep voice.
        let levels = zip(energy, lastEnergy ?? energy).map { log(($0 + $1) / 2 + 1e-12) / 2 }
        lastEnergy = energy

        usual = max(loudness, usual * pow(0.5, VoiceFrame.seconds / 20))
        if loudness > max(0.0015, usual * 0.05) {
            voiced = min(voiced + 1, Self.remembers)
            for i in means.indices { means[i] += (levels[i] - means[i]) / voiced }
        }
        // The floor drops at once and creeps up, so talking doesn't lift it.
        let floors = zip(levels, self.floors ?? levels).map { min($0, $1 + 0.2 * VoiceFrame.seconds) }
        self.floors = floors

        var frame = VoiceFrame(levels: .zero, floor: .zero)
        for i in means.indices {
            frame.levels[i] = voiced > 0 ? Float(max(levels[i] - means[i], -4.5)) : -4.5
            frame.floor[i] = voiced > 0 ? Float(max(floors[i] - means[i], -9)) : -9
        }
        return frame
    }
}

// MARK: - The text

/// The kinds of sound a word is made of, as far as they can be told apart by loudness alone.
enum SpokenSound: Int, CaseIterable {
    case open, round, front, hiss, breath, stop, voicedStop, nasal, liquid, other, silence

    static let bands = 5

    /// How loud each band is in a sound like this next to the voice's usual, and how much that
    /// varies. Measured on 48 minutes of LibriVox recordings by four narrators, at 1x and 1.5x.
    private static let measured: [(level: [Float], spread: [Float])] = [
        ([0.5, 0.6, 0.6, 0.5, 0.3], [0.8, 0.9, 0.9, 0.9, 0.8]),
        ([0.6, 0.7, 0.6, 0.3, 0.1], [0.6, 0.7, 0.7, 0.7, 0.7]),
        ([0.5, 0.5, 0.3, 0.3, 0.1], [0.7, 0.8, 0.9, 0.8, 0.8]),
        ([-2.0, -1.9, -1.2, -0.5, 0.5], [1.0, 0.8, 0.8, 1.0, 1.2]),
        ([-1.8, -1.9, -1.7, -1.5, -1.2], [1.3, 1.2, 1.1, 1.1, 1.2]),
        ([-2.2, -2.3, -2.0, -1.8, -1.5], [1.1, 1.1, 1.2, 1.3, 1.5]),
        ([-1.7, -2.1, -2.1, -2.1, -2.1], [1.4, 1.3, 1.2, 1.3, 1.3]),
        ([-0.2, -0.6, -0.9, -1.1, -1.3], [1.0, 1.0, 0.9, 0.9, 0.9]),
        ([-0.8, -0.9, -0.9, -1.0, -1.1], [1.3, 1.3, 1.2, 1.2, 1.2]),
        ([-0.4, -0.5, -0.6, -0.6, -0.6], [1.3, 1.2, 1.1, 1.0, 1.0]),
        ([-3.4, -3.7, -3.4, -3.3, -3.3], [0.6, 0.6, 0.9, 1.0, 0.9]),
    ]

    /// How well a frame fits each kind of sound (by `rawValue`), 1 for the best.
    static func fits(_ frame: VoiceFrame) -> [Double] {
        var scores = measured.map { sound -> Double in
            var score = 0.0
            for band in 0 ..< bands {
                // Nothing sounds quieter than what's there all the time.
                let level = log(exp(Double(sound.level[band])) + exp(Double(frame.floor[band]) + 0.5))
                let spread = Double(sound.spread[band])
                let off = (Double(frame.levels[band]) - level) / spread
                score -= off * off / 2 + log(spread)
            }
            return score
        }
        let best = scores.max() ?? 0
        // Frames next to each other say much the same: each counts for a tenth.
        for i in scores.indices { scores[i] = exp(max((scores[i] - best) / 10, -12)) }
        return scores
    }

    private static let pairs: [(letters: String, sounds: [SpokenSound])] = [
        ("tch", [.hiss]), ("sch", [.hiss]), ("sh", [.hiss]), ("ch", [.hiss]), ("dg", [.hiss]),
        ("th", [.breath]), ("ph", [.breath]), ("wh", [.liquid]), ("ck", [.stop]),
        ("ng", [.nasal]), ("qu", [.stop, .liquid]),
    ]

    /// The sounds of a word (a `SpokenWord`'s key), roughly, and how many seconds each takes
    /// at an ordinary pace. English spelling, but any language's vowels are vowels.
    static func sounds(of word: String) -> [(sound: SpokenSound, seconds: Double)] {
        let letters = spoken(Array(word))
        var out: [(sound: SpokenSound, seconds: Double)] = []
        var i = 0
        while i < letters.count {
            if let pair = pairs.first(where: { letters[i...].starts(with: $0.letters) }) {
                out += pair.sounds.map { ($0, $0.seconds) }
                i += pair.letters.count
                continue
            }
            let letter = letters[i]
            let next = i + 1 < letters.count ? letters[i + 1] : nil
            if letter == "g", next == "h" {
                // "night", "though": silent, except to start with.
                if i == 0 { out.append((.voicedStop, SpokenSound.voicedStop.seconds)) }
                i += 2
                continue
            }
            if isVowel(letter) || letter == "y" && i > 0 {
                // Vowels together make one syllable's worth, a longer one.
                var end = i + 1
                while end < letters.count, isVowel(letters[end]) || letters[end] == "y"
                    || letters[end] == "w" && !(end + 1 < letters.count && isVowel(letters[end + 1])) { end += 1 }
                let sound: SpokenSound = letter == "a" ? .open : letter == "o" || letter == "u" ? .round : .front
                out.append((sound, end - i > 1 ? 0.14 : 0.10))
                i = end
                continue
            }
            let isSoft = next.map { "eiy".contains($0) } ?? false
            let sound: SpokenSound = switch letter {
            case "s", "z", "j": .hiss
            case "c": isSoft ? .hiss : .stop
            case "g": isSoft && next != "i" ? .hiss : .voicedStop
            case "x", "p", "t", "k", "q": .stop
            case "b", "d": .voicedStop
            case "f", "v", "h": .breath
            case "m", "n": .nasal
            case "l", "r", "w": .liquid
            case "y": .front
            default: .other
            }
            out.append((sound, sound.seconds))
            if letter == "x" { out.append((.hiss, SpokenSound.hiss.seconds)) }
            // "letter": two of them sound like one.
            i += next == letter ? 2 : 1
        }
        return out.isEmpty ? [(.other, SpokenSound.other.seconds)] : out
    }

    private var seconds: Double {
        switch self {
        case .open, .round, .front, .hiss: 0.10
        case .stop: 0.09
        case .breath, .voicedStop, .nasal: 0.07
        case .liquid: 0.05
        case .other: 0.13
        case .silence: 0
        }
    }

    private static func isVowel(_ letter: Character) -> Bool { "aeiou".contains(letter) }

    /// Without the "e" nobody says: "gave", "looked", "times".
    private static func spoken(_ letters: [Character]) -> [Character] {
        let count = letters.count
        func hasVowel(in part: ArraySlice<Character>) -> Bool { part.contains { isVowel($0) || $0 == "y" } }
        if count > 2, letters[count - 1] == "e", !isVowel(letters[count - 2]), hasVowel(in: letters[..<(count - 1)]) {
            return Array(letters.dropLast())
        }
        guard count > 3, letters[count - 2] == "e", hasVowel(in: letters[..<(count - 2)]) else { return letters }
        let before = letters[count - 3]
        let isSilent = switch letters[count - 1] {
        case "d": !isVowel(before) && !"td".contains(before)
        case "s": !isVowel(before) && !"szxhcg".contains(before)
        default: false
        }
        return isSilent ? letters.dropLast(2) + letters.suffix(1) : letters
    }
}

// MARK: - Where in the text the voice is

/// Follows the narrator from sound to sound through the text (a hidden Markov model, the way
/// speech is lined up with a transcript, but as it's heard). Speech-to-text says roughly where
/// they are (`hear(word:at:)`), dated; the sound since then is gone over again from there.
struct NarrationFollower {
    let book: BookWords

    /// The text around the narrator as a row of moments, about 0.03 seconds each at an ordinary
    /// pace, with one for the silence there may be after each word.
    private struct Stretch {
        var words: Range<Int> = 0 ..< 0
        /// By word (from `words.lowerBound`): its first moment, and one past its last.
        var starts: [Int] = [0]
        var pauses: [Double] = []
        /// By moment: the sound, the word (from `words.lowerBound`), how likely it is to be over
        /// after a frame at an ordinary pace, and the seconds of speech before it.
        var sounds: [Int] = []
        var word: [Int] = []
        var ends: [Double] = []
        var seconds: [Double] = []
        /// The "he said"s, by the moment of silence before each: the first moment past it.
        var leaps: [Int: Int] = [:]

        /// The silence after a word.
        func silence(after word: Int) -> Int { starts[word + 1] - 1 }
    }

    /// How likely the voice is to be at each moment from `start` on.
    private struct Belief {
        var start = 0
        var odds: [Double] = []

        func odds(at moment: Int) -> Double {
            let i = moment - start
            return odds.indices.contains(i) ? odds[i] : 0
        }
    }

    private struct Heard {
        var belief: Belief
        /// The same without what speech-to-text said about this very frame.
        var unaided: Belief?
        /// How each kind of sound fits; nil when there was no sound to go by.
        var fits: [Double]?
        /// Seconds of speech up to and including this frame.
        var voiced: TimeInterval
    }

    private var text = Stretch()
    private var belief = Belief()
    /// The last few seconds, a frame at a time, and how many frames came before them.
    private var recent: [Heard] = []
    private var dropped = 0
    private var voiced: TimeInterval = 0
    /// How fast they speak, 1 for an ordinary pace, and what that was learned from.
    private(set) var pace = 1.0
    private var milestones: [(seconds: Double, voiced: TimeInterval)] = []
    /// How likely this narrator is to leave out a "he said", from what became of the others.
    private(set) var leavesOut = Self.usuallyLeavesOut
    private var lastTag: Range<Int>?
    /// The word last pointed at.
    private(set) var shown: Int?

    /// Most narrators read them all; a cast reads hardly any. Each one says a little about the
    /// next, and none makes it certain: a glow that skips words being said is as wrong as one
    /// that waits for words that aren't. Measured on the recordings the sounds come from.
    private static let usuallyLeavesOut = 0.1
    private static let sureOfALeap = 0.7
    /// Speech-to-text can be a few seconds late.
    private static let keeps = 600
    private static let moment = 0.03
    private static let learnsFrom: TimeInterval = 7
    /// How long it carries on by itself when speech-to-text says nothing new.
    private static let patience: TimeInterval = 4
    private static let patienceWithoutSound: TimeInterval = 1.4
    /// Further back than this, they skipped back; a changed mind is only a word or two.
    private static let skip = 5

    init(book: BookWords) {
        self.book = book
    }

    /// Seconds of sound so far.
    var seconds: TimeInterval { Double(dropped + recent.count) * VoiceFrame.seconds }

    /// The next hundredth of a second, or nil when time passed with no sound to go by.
    mutating func hear(_ frame: VoiceFrame?) {
        if frame?.isQuiet != true { voiced += VoiceFrame.seconds }
        let fits = frame.map(SpokenSound.fits)
        let isWaiting = voiced - (milestones.last?.voiced ?? 0) > (frame == nil ? Self.patienceWithoutSound : Self.patience)
        if !isWaiting { move(fits) }
        recent.append(Heard(belief: belief, fits: fits, voiced: voiced))
        if recent.count > Self.keeps + 100 {
            recent.removeFirst(100)
            dropped += 100
        }
    }

    /// Speech-to-text had got to this word, this many seconds into the sound.
    mutating func hear(word: Int, at time: TimeInterval) {
        guard word >= 0, word < book.count else { return }
        prepare(around: word)
        let end = text.silence(after: word - text.words.lowerBound)
        let frame = min(max(0, Int((time / VoiceFrame.seconds).rounded()) - 1 - dropped), recent.count - 1)
        learnPace(at: text.seconds[end], voiced: frame >= 0 ? recent[frame].voiced : 0)

        // Where they were at that moment, knowing that. Speech-to-text needs to hear a little
        // past a word before it says it, more often too much than too little.
        // It sends a second's words one after another, all dated the same: the last one counts.
        let before = frame >= 0 ? recent[frame].unaided ?? recent[frame].belief : Belief()
        let near = max(0, end - 60) ... min(text.sounds.count - 1, end + 90)
        let leaps = near.compactMap { from in
            text.leaps[from].map { (from: from, to: $0, seconds: text.seconds[$0] - text.seconds[from]) }
        }
        belief = Belief(start: near.lowerBound, odds: near.map { moment in
            let known = before.odds(at: moment)
            var fit = 0.7
            if moment != end {
                func fits(_ seconds: Double) -> Double {
                    let past = seconds / pace - 0.14
                    let off = past / (past < 0 ? 0.06 : 0.25)
                    return exp(-off * off / 2)
                }
                let away = text.seconds[moment] - text.seconds[end]
                fit = fits(away)
                // Nearer than it looks when a "he said" in between was left out.
                for leap in leaps where min(moment, end) <= leap.from && leap.to <= max(moment, end) {
                    fit = max(fit, fits(away + (away < 0 ? leap.seconds : -leap.seconds)))
                }
            }
            return (known + 7e-6) * (fit + (known > 0 ? 0.001 : 0))
        })
        trim()
        guard frame >= 0 else { return }
        recent[frame].belief = belief
        recent[frame].unaided = before
        for later in recent.indices.dropFirst(frame + 1) {
            move(recent[later].fits)
            recent[later].belief = belief
            recent[later].unaided = nil
        }
    }

    /// A "he said" was read out, or wasn't: what to expect of the next one.
    mutating func hear(tag: Range<Int>, wasSaid: Bool) {
        guard tag != lastTag else { return }
        lastTag = tag
        leavesOut += ((wasSaid ? 0.02 : 0.8) - leavesOut) * 0.15
        // Words nobody said took no time.
        guard !wasSaid, text.words.contains(tag.lowerBound), text.words.contains(tag.upperBound) else { return }
        let start = text.seconds[text.starts[tag.lowerBound - text.words.lowerBound]]
        let length = text.seconds[text.starts[tag.upperBound - text.words.lowerBound]] - start
        for i in milestones.indices where milestones[i].seconds <= start { milestones[i].seconds += length }
    }

    /// The word being spoken now, `ago` seconds back, or that much further on when it's below
    /// zero. It never steps back unless the narrator did.
    mutating func word(ago: TimeInterval = 0) -> Int? {
        let frames = Int((max(0, ago) / VoiceFrame.seconds).rounded())
        let belief = frames == 0 || recent.isEmpty ? belief : recent[max(0, recent.count - 1 - frames)].belief
        guard var moment = likeliest(in: belief) else { return shown }
        if ago < 0 {
            // Not past a pause, coming or begun: there's no telling how long it takes.
            let now = moment
            let on = text.seconds[now] - ago * pace
            while moment + 1 < text.sounds.count, text.seconds[moment + 1] <= on {
                if text.sounds[moment] == SpokenSound.silence.rawValue, moment == now || text.pauses[text.word[moment]] > 0.5 { break }
                moment += 1
            }
        }
        let word = text.words.lowerBound + text.word[moment]
        if shown.map({ word > $0 || $0 - word > Self.skip }) ?? true { shown = word }
        return shown
    }

    /// Where the voice is. Past a "he said" that may have been left out only once that's fairly
    /// sure: until then, it's where it would be if it wasn't.
    private func likeliest(in belief: Belief) -> Int? {
        guard let middle = middle(of: belief) else { return nil }
        guard let shown, let past = text.leaps.values.filter({ $0 <= middle && text.words.lowerBound + text.word[$0] > shown }).max(),
              past > belief.start else { return middle }
        let short = Belief(start: belief.start, odds: Array(belief.odds.prefix(past - belief.start)))
        let odds = short.odds.reduce(0, +)
        return odds > 1 - Self.sureOfALeap ? self.middle(of: Belief(start: short.start, odds: short.odds.map { $0 / odds })) : middle
    }

    /// As likely to be before this as after it.
    private func middle(of belief: Belief) -> Int? {
        var sum = 0.0
        for (i, odds) in belief.odds.enumerated() {
            sum += odds
            if sum >= 0.5 { return belief.start + i }
        }
        return belief.odds.isEmpty ? nil : belief.start + belief.odds.count - 1
    }

    // MARK: Moving on

    /// A frame later: the voice stayed where it was or moved on, and what was heard says which.
    private mutating func move(_ fits: [Double]?) {
        guard !belief.odds.isEmpty else { return }
        let start = belief.start
        let last = text.sounds.count - 1
        var odds = [Double](repeating: 0, count: min(belief.odds.count + 4, last - start + 1))
        /// On to the word after a silence, or to the one after the "he said" that comes next.
        func goOn(from silence: Int, _ share: Double) {
            guard let to = text.leaps[silence] else {
                odds[silence + 1 - start] += share
                return
            }
            if to - start >= odds.count { odds += [Double](repeating: 0, count: to - start + 1 - odds.count) }
            odds[silence + 1 - start] += share * (1 - leavesOut)
            odds[to - start] += share * leavesOut
        }
        for (i, here) in belief.odds.enumerated() where here > 0 {
            let moment = start + i
            let word = text.word[moment]
            let silence = text.silence(after: word)
            if moment == silence {
                let leaves = moment < last ? text.ends[moment] : 0
                odds[i] += here * (1 - leaves)
                if leaves > 0 { goOn(from: moment, here * leaves) }
                continue
            }
            let leaves = min(0.95, text.ends[moment] * pace)
            odds[i] += here * (1 - leaves)
            // A fast voice can go by two or three in one frame.
            var rest = here * leaves
            for step in 1 ... 3 {
                if moment + step == silence {
                    let pause = silence < last ? text.pauses[word] : 1
                    odds[i + step] += rest * pause
                    if silence < last { goOn(from: silence, rest * (1 - pause)) }
                    break
                }
                let onward = step == 3 ? 0 : leaves * 0.35
                odds[i + step] += rest * (1 - onward)
                rest *= onward
            }
        }
        if let fits { for i in odds.indices { odds[i] *= fits[text.sounds[start + i]] } }
        belief.odds = odds
        trim()
    }

    /// Lets go of what's next to impossible.
    private mutating func trim() {
        let least = (belief.odds.max() ?? 0) * 1e-6
        guard least > 0, let first = belief.odds.firstIndex(where: { $0 >= least }),
              let last = belief.odds.lastIndex(where: { $0 >= least }) else { return }
        let sum = belief.odds[first ... last].reduce(0, +)
        belief = Belief(start: belief.start + first, odds: belief.odds[first ... last].map { $0 / sum })
    }

    private mutating func learnPace(at seconds: Double, voiced: TimeInterval) {
        if let last = milestones.last {
            // Guesses come a few words at a time, all dated the same: only the last of them is
            // where they had got to.
            if voiced <= last.voiced { milestones.removeLast() }
            // They skipped.
            if seconds < last.seconds - 1.5 || seconds - last.seconds > 8 { milestones = [] }
        }
        milestones.append((seconds, voiced))
        milestones.removeAll { voiced - $0.voiced > Self.learnsFrom }
        guard let first = milestones.first, voiced - first.voiced >= 1.5 else { return }
        let lately = (seconds - first.seconds) / (voiced - first.voiced)
        pace = min(4, max(0.4, pace * pow(max(lately, 0.1) / pace, 0.15)))
    }

    // MARK: The text ahead

    /// Lays out the text from a little before this word to a few minutes past it.
    private mutating func prepare(around word: Int) {
        guard word < text.words.lowerBound + 20 && text.words.lowerBound > 0 || word + 100 > text.words.upperBound && text.words.upperBound < book.count
            || text.words.isEmpty else { return }
        let old = text
        text = Stretch()
        text.words = max(0, word - 60) ..< min(book.count, word + 500)
        var seconds = 0.0
        for (i, word) in text.words.enumerated() {
            let isPause = book.isBeforePause(word)
            // Words are drawn out before a pause.
            let length = isPause ? 1.2 : 0.8
            for (sound, usual) in SpokenSound.sounds(of: book.key(of: word)) {
                let moments = max(1, Int((usual * length / Self.moment).rounded()))
                let each = usual * length / Double(moments)
                for _ in 0 ..< moments {
                    text.sounds.append(sound.rawValue)
                    text.word.append(i)
                    text.ends.append(VoiceFrame.seconds / each)
                    text.seconds.append(seconds)
                    seconds += each
                }
            }
            text.sounds.append(SpokenSound.silence.rawValue)
            text.word.append(i)
            text.ends.append(VoiceFrame.seconds / (isPause ? 0.8 : 0.15))
            text.seconds.append(seconds)
            text.pauses.append(isPause ? 0.95 : 0.08)
            text.starts.append(text.sounds.count)
        }
        for word in text.words {
            guard let tag = book.tag(after: word), text.words.contains(tag.upperBound) else { continue }
            text.leaps[text.silence(after: word - text.words.lowerBound)] = text.starts[tag.upperBound - text.words.lowerBound]
        }
        // What was worked out so far, in the new numbers.
        guard !old.words.isEmpty, old.words.overlaps(text.words) else {
            belief = Belief()
            for i in recent.indices { (recent[i].belief, recent[i].unaided) = (Belief(), nil) }
            milestones = []
            return
        }
        let shared = max(old.words.lowerBound, text.words.lowerBound)
        let was = old.starts[shared - old.words.lowerBound], now = text.starts[shared - text.words.lowerBound]
        let later = text.seconds[now] - old.seconds[was]
        func moved(_ belief: Belief) -> Belief {
            let start = belief.start + now - was
            return start < 0 || start + belief.odds.count > text.sounds.count ? Belief() : Belief(start: start, odds: belief.odds)
        }
        belief = moved(belief)
        for i in recent.indices {
            recent[i].belief = moved(recent[i].belief)
            recent[i].unaided = recent[i].unaided.map(moved)
        }
        milestones = milestones.map { ($0.seconds + later, $0.voiced) }
    }
}
