import Foundation

/// How much of a book was read in how much time, for the reader's own pages an hour. Only
/// ordinary reading goes in: page turns, a narrator followed, audio played. Jumps, skips and
/// breaks are left out by whoever adds to it, so the two numbers always belong together.
struct ReadingMeasure: Equatable {
    /// Percent of the whole book, and the real seconds it took.
    private(set) var percent = 0.0
    private(set) var seconds = 0.0
    /// The audio's speed times the seconds it played at, for the average.
    private var spedSeconds = 0.0
    private var secondsWithSpeed = 0.0

    var speed: Double? { secondsWithSpeed > 0 ? spedSeconds / secondsWithSpeed : nil }

    /// Less than this says nothing yet, and waits for more.
    var isWorthSending: Bool { seconds >= 20 && percent >= 0.01 }

    mutating func add(percent: Double, seconds: Double, speed: Double? = nil) {
        guard percent > 0, seconds > 0, percent.isFinite, seconds.isFinite else { return }
        self.percent += percent
        self.seconds += seconds
        guard let speed else { return }
        spedSeconds += speed * seconds
        secondsWithSpeed += seconds
    }

    mutating func add(_ other: ReadingMeasure) {
        percent += other.percent
        seconds += other.seconds
        spedSeconds += other.spedSeconds
        secondsWithSpeed += other.secondsWithSpeed
    }

    /// As it goes with a log (`progress_events.measured`), which the database keeps where only
    /// this reader can see it.
    struct Sent: Encodable, Equatable {
        var percent: Double?
        var seconds: Int?
        var speed: Double?
        let listening: Bool
    }

    func sent(listening: Bool) -> Sent {
        Sent(percent: (min(100, percent) * 1000).rounded() / 1000, seconds: Int(min(86_400, seconds).rounded()),
             speed: speed.flatMap(Self.knownSpeed), listening: listening)
    }

    /// The speed an Audible screenshot showed; nil when it showed none.
    static func shown(speed: Double?) -> Sent? {
        speed.flatMap(knownSpeed).map { Sent(speed: $0, listening: true) }
    }

    /// What players offer; anything else was misread.
    private static func knownSpeed(_ speed: Double) -> Double? {
        (0.5 ... 3.5).contains(speed) ? (speed * 100).rounded() / 100 : nil
    }
}
