import Foundation

// Reading at a set speed, with no narrator: the reader follows the highlight, to keep their
// mind on the page or to practice reading faster. All of it is plain arithmetic; `ReadAlong`
// moves the page and the highlight.

/// Goes through a book's words at so many a minute.
///
/// Long words get longer than short ones and a word before punctuation gets a beat more, the
/// way eyes move; over the book it still comes to the speed asked for. It only moves when told
/// time has passed, so whatever holds the page (a turn, a menu, another app) holds it too.
struct ReadingPacer {
    static let speeds: ClosedRange<Int> = 100 ... 600
    static let step = 10
    /// Adults read about 240 to 260 words a minute (Brysbaert 2019).
    static let usualSpeed = 240

    let book: BookWords
    /// Words a minute.
    private(set) var speed: Int
    /// The word to read now; the book's word count once it's through.
    private(set) var word = 0
    /// How much of that word's time has passed, 0 to 1.
    private var part = 0.0
    /// Seconds before it moves on, while the reader's eyes find it.
    private var rest: TimeInterval = 0
    /// What an ordinary word takes, in letters.
    private let usualLength: Double

    init(book: BookWords, speed: Int) {
        self.book = book
        self.speed = Self.clamp(speed)
        let total = (0 ..< book.count).reduce(0) { $0 + Self.length(of: $1, in: book) }
        usualLength = max(1, total / Double(max(1, book.count)))
    }

    static func clamp(_ speed: Int) -> Int { min(speeds.upperBound, max(speeds.lowerBound, speed)) }

    private static func length(of word: Int, in book: BookWords) -> Double {
        Double(book.letters(before: word + 1) - book.letters(before: word)) + (book.isBeforePunctuation(word) ? 3 : 0)
    }

    var isAtEnd: Bool { word >= book.count }

    mutating func setSpeed(_ speed: Int) { self.speed = Self.clamp(speed) }

    /// Waits on the word for a moment.
    mutating func rest(for seconds: TimeInterval) { rest = seconds }

    /// Goes to a word and waits there for a moment.
    mutating func go(to word: Int, resting seconds: TimeInterval) {
        self.word = min(max(0, word), book.count)
        part = 0
        rest = seconds
    }

    /// Time went by with the page in front of the reader. Answers how much of it was reading,
    /// and how many words that got through.
    mutating func advance(by time: TimeInterval) -> (seconds: TimeInterval, words: Int) {
        guard !isAtEnd, time > 0 else { return (0, 0) }
        let waited = min(rest, time)
        rest -= waited
        let reading = time - waited
        let from = word
        var letters = reading / 60 * Double(speed) * usualLength
        while letters > 0, !isAtEnd {
            let length = Self.length(of: word, in: book)
            let left = length * (1 - part)
            if letters < left {
                part += letters / length
                break
            }
            letters -= left
            word += 1
            part = 0
        }
        return (reading, word - from)
    }
}

/// The training side of reading at a set speed: going a little faster every few minutes, and
/// how fast the last few times were. The pacer works the same without it.
struct SpeedTraining: Codable, Equatable {
    /// Go faster by a step every `interval` of reading.
    var speedsUp = false
    /// Words a minute over each of the last few times, oldest first.
    private(set) var recent: [Int] = []

    /// This time's reading so far.
    private var seconds: TimeInterval = 0
    private var words = 0
    private var sinceFaster: TimeInterval = 0

    static let interval: TimeInterval = 5 * 60
    private static let kept = 3
    /// Shorter than this says nothing about anyone's speed.
    private static let leastWorthKeeping: TimeInterval = 2 * 60

    /// Only the choice and the past speeds are saved.
    private enum CodingKeys: String, CodingKey { case speedsUp, recent }

    /// Takes a stretch of reading; true when it's time to go a step faster.
    mutating func read(seconds: TimeInterval, words: Int) -> Bool {
        self.seconds += seconds
        self.words += words
        guard speedsUp else {
            sinceFaster = 0
            return false
        }
        sinceFaster += seconds
        guard sinceFaster >= Self.interval else { return false }
        sinceFaster = 0
        return true
    }

    /// This time is over.
    mutating func finish() {
        if seconds >= Self.leastWorthKeeping {
            recent = Array((recent + [Int((Double(words) / seconds * 60).rounded())]).suffix(Self.kept))
        }
        seconds = 0
        words = 0
        sinceFaster = 0
    }
}
