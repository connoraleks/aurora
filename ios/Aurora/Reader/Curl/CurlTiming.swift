import Foundation
import os
import QuartzCore

/// Times every page turn, so a run on a real phone says where a turn isn't smooth: how long
/// it took to start, how many frames came late while it moved, and what landing cost.
///
/// On in debug builds, and in any build once the `reader.curlTiming` default is set. One line
/// per turn goes to the log (category "curl"); debug builds also keep them in
/// `tmp/curl-timing.log` in the app's container, to copy off a phone.
@MainActor
final class CurlTiming {
    static let isOn: Bool = {
        #if DEBUG
        return true
        #else
        return UserDefaults.standard.bool(forKey: "reader.curlTiming")
        #endif
    }()

    /// What one turn cost.
    struct Turn: Equatable {
        /// "tap" or "drag".
        var kind: String
        var forward: Bool
        var spread: Bool
        /// From the tap or the drag's first movement until the turn was set up.
        var setupMs: Double = 0
        /// Pictures of pages that had to be made during setup (0 when they were ready).
        var picturesMade: Int = 0
        /// Until the first frame of the turn was on its way to the screen.
        var firstFrameMs: Double = 0
        /// Frames drawn, and the screen's own time for one.
        var frames: Int = 0
        var frameMs: Double = 0
        /// Frames that came over 1.5 (late) and over 3 (very late) frame times after the last.
        var late: Int = 0
        var veryLate: Int = 0
        var worstGapMs: Double = 0
        /// The longest our own work for one frame took.
        var worstDrawMs: Double = 0
        /// Start to landing.
        var totalMs: Double = 0
        /// Swapping the real page in and telling the app where the reader is.
        var landingMs: Double = 0
        /// The longest wait between frames in the 300 ms after landing (the next pages
        /// getting ready).
        var afterGapMs: Double = 0
        var completed = true

        var line: String {
            let name = "\(kind) \(forward ? "forward" : "back")\(spread ? " spread" : "")\(completed ? "" : " (put back)")"
            return String(
                format: "curl %@: setup %.1f ms (%d pictures made), first frame %.1f ms, %d frames in %.0f ms at %.1f ms each, %d late, %d very late (worst gap %.1f ms, worst draw %.1f ms), landing %.1f ms, after landing worst gap %.1f ms",
                name, setupMs, picturesMade, firstFrameMs, frames, totalMs, frameMs, late, veryLate, worstGapMs, worstDrawMs, landingMs, afterGapMs
            )
        }
    }

    #if DEBUG
    /// Set by the showcase harness to collect the lines.
    static var sink: ((String) -> Void)?
    #endif

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "aurora", category: "curl")
    private static let signposter = OSSignposter(subsystem: Bundle.main.bundleIdentifier ?? "aurora", category: .pointsOfInterest)

    private var turn: Turn?
    private var startedAt: CFTimeInterval = 0
    private var lastFrameAt: CFTimeInterval = 0
    private var interval: OSSignpostIntervalState?
    /// A landed turn whose 300 ms afterwards are still being watched.
    private var landed: Turn?
    private var watch: CADisplayLink?
    private var watchUntil: CFTimeInterval = 0
    private var watchLastAt: CFTimeInterval = 0

    /// A turn was set up. `start` is when the tap or the drag's movement arrived.
    func begin(kind: String, forward: Bool, spread: Bool, since start: CFTimeInterval, picturesMade: Int) {
        guard Self.isOn else { return }
        report()
        startedAt = start
        lastFrameAt = 0
        var turn = Turn(kind: kind, forward: forward, spread: spread)
        turn.setupMs = (CACurrentMediaTime() - start) * 1000
        turn.picturesMade = picturesMade
        self.turn = turn
        interval = Self.signposter.beginInterval("page turn")
    }

    /// The first frame of the turn was drawn and handed over.
    func firstFrameDrawn() {
        guard turn != nil else { return }
        turn?.firstFrameMs = (CACurrentMediaTime() - startedAt) * 1000
    }

    /// One frame of the turn, with how long drawing it took.
    func frame(_ link: CADisplayLink, drawMs: Double) {
        guard var turn else { return }
        // The time the screen gives one frame at the rate it's running the turn at.
        let frame = max(link.targetTimestamp - link.timestamp, 1.0 / 120)
        if lastFrameAt > 0 {
            let gap = link.timestamp - lastFrameAt
            if gap > frame * 1.5 { turn.late += 1 }
            if gap > frame * 3 { turn.veryLate += 1 }
            turn.worstGapMs = max(turn.worstGapMs, gap * 1000)
        }
        lastFrameAt = link.timestamp
        turn.frames += 1
        turn.frameMs = frame * 1000
        turn.worstDrawMs = max(turn.worstDrawMs, drawMs)
        self.turn = turn
    }

    /// The turn ended; `landingMs` is what handing back to the real pages took.
    func end(completed: Bool, landingMs: Double) {
        guard var turn else { return }
        self.turn = nil
        turn.completed = completed
        turn.landingMs = landingMs
        turn.totalMs = (CACurrentMediaTime() - startedAt) * 1000
        if let interval { Self.signposter.endInterval("page turn", interval) }
        interval = nil
        // Watch the frames just after landing: work that waits for the turn to end (the next
        // pages' pictures) lands there, and is felt when the reader taps again at once.
        landed = turn
        watchLastAt = 0
        watchUntil = CACurrentMediaTime() + 0.3
        watch?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(watchFrame(_:)))
        link.add(to: .main, forMode: .common)
        watch = link
    }

    @objc private func watchFrame(_ link: CADisplayLink) {
        if watchLastAt > 0, var turn = landed {
            turn.afterGapMs = max(turn.afterGapMs, (link.timestamp - watchLastAt) * 1000)
            landed = turn
        }
        watchLastAt = link.timestamp
        if link.timestamp >= watchUntil { report() }
    }

    /// Writes out the turn that landed, if one is waiting.
    private func report() {
        watch?.invalidate()
        watch = nil
        guard let turn = landed else { return }
        landed = nil
        let line = turn.line
        Self.log.notice("\(line, privacy: .public)")
        #if DEBUG
        Self.sink?(line)
        Self.append(line)
        #endif
    }

    #if DEBUG
    private static func append(_ line: String) {
        let url = FileManager.default.temporaryDirectory.appending(path: "curl-timing.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp) \(line)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }
    #endif
}
