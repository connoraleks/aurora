import Foundation

/// One audio file of an audiobook on this phone.
struct AudioTrack: Codable, Hashable {
    /// File name inside the audiobook's own folder.
    var fileName: String
    var seconds: Double
}

/// A chapter mark: its name and where it starts, in seconds from the start of the first file.
struct AudioMark: Codable, Hashable {
    var title: String
    var start: Double
}

/// An audiobook file's own facts and where the listener is in it.
struct LocalAudio: Codable, Hashable {
    /// The files in playing order: one M4B, or one MP3 per part.
    var tracks: [AudioTrack]
    /// From the file's own chapter marks, or one per file. Empty when the file has neither.
    var chapters: [AudioMark]
    /// Where the listener is, in seconds from the start of the first file.
    var position: Double = 0
    var narrators: [String]?
    /// When it last played, so picking it up after a while starts a little earlier.
    var lastPlayedAt: Date?
    /// How this file's times line up with the book's text, from the book's chapter lists
    /// the last time they were fetched. Kept so listening offline counts the same way.
    var map: AudioPlace?

    var totalSeconds: Double { tracks.reduce(0) { $0 + $1.seconds } }
}

/// The files of an audiobook as one timeline: seconds from the start of the first file,
/// to and from a file and a time inside it.
struct AudioTimeline: Equatable {
    /// Where each file starts.
    let starts: [Double]
    let lengths: [Double]
    let total: Double

    init(tracks: [AudioTrack]) {
        var starts: [Double] = []
        var at = 0.0
        for track in tracks {
            starts.append(at)
            at += max(0, track.seconds)
        }
        self.starts = starts
        lengths = tracks.map { max(0, $0.seconds) }
        total = at
    }

    /// The file playing at `time`, and how far into it. The very end is the end of the last file.
    func locate(_ time: Double) -> (track: Int, offset: Double) {
        guard !starts.isEmpty else { return (0, 0) }
        let t = min(max(0, time), total)
        var index = starts.count - 1
        for (i, start) in starts.enumerated() where t < start + lengths[i] {
            index = i
            break
        }
        return (index, min(max(0, t - starts[index]), lengths[index]))
    }

    func time(track: Int, offset: Double) -> Double {
        guard starts.indices.contains(track) else { return 0 }
        return min(total, starts[track] + min(max(0, offset), lengths[track]))
    }
}

/// Finding the chapter that is playing.
enum AudioMarks {
    /// The marks as the listener sees them: one called only "12" is "Chapter 12" (`Chapters.names`).
    static func named(_ marks: [AudioMark]) -> [AudioMark] {
        zip(marks, Chapters.names(marks.map(\.title))).map { AudioMark(title: $1, start: $0.start) }
    }

    /// The chapter playing at `time`: the last one that has started. Nil without chapters.
    static func index(at time: Double, in marks: [AudioMark]) -> Int? {
        guard !marks.isEmpty else { return nil }
        var found = 0
        // A hair of tolerance: a seek to a chapter's start lands a few milliseconds short.
        for (i, mark) in marks.enumerated() where mark.start <= time + 0.05 { found = i }
        return found
    }

    /// Where chapter `index` starts and ends on the timeline.
    static func range(of index: Int, in marks: [AudioMark], total: Double) -> ClosedRange<Double> {
        guard marks.indices.contains(index) else { return 0 ... max(0, total) }
        // The first chapter runs from the very start, whatever its mark says.
        let start = index == 0 ? 0 : min(marks[index].start, total)
        let end = index + 1 < marks.count ? min(marks[index + 1].start, total) : total
        return start ... max(start, end)
    }
}

/// Converts between a time in this audiobook and a percent of the book, so listening and
/// reading the same book land on the same spot.
///
/// With no chapter lists to go by, it is plain time: halfway through the audio is 50%.
/// When the book has a text chapter list (measured from an EPUB) and the audio's chapters
/// match it by name, each matched chapter start pins the audio to the text there, and
/// times in between are spread evenly. Narration runs at a steady pace, so a pin far from
/// plain time means the names matched by accident ("Track 12" is not "Chapter 12"), and
/// then none of the pins are trusted.
struct AudioPlace: Codable, Hashable {
    struct Anchor: Codable, Hashable {
        var seconds: Double
        var percent: Double
    }

    /// In order, from (0, 0%) to (the end, 100%).
    let anchors: [Anchor]
    let total: Double

    /// The furthest a real chapter pin sits from plain time, in percent points.
    static let maxDrift = 10.0

    init(total: Double, chapters: [Chapters.Chapter] = []) {
        let total = max(1, total)
        self.total = total
        var pins: [Anchor] = []
        var trusted = true
        var last = Anchor(seconds: 0, percent: 0)
        for chapter in chapters {
            guard let start = chapter.audioStart else { continue }
            let seconds = Double(start)
            guard seconds > last.seconds, seconds < total, chapter.startPercent >= last.percent, chapter.startPercent < 100 else { continue }
            if abs(chapter.startPercent - seconds / total * 100) > Self.maxDrift { trusted = false }
            last = Anchor(seconds: seconds, percent: chapter.startPercent)
            pins.append(last)
        }
        anchors = [Anchor(seconds: 0, percent: 0)] + (trusted ? pins : []) + [Anchor(seconds: total, percent: 100)]
    }

    /// The best conversion for this file: its own chapter marks against the book's text
    /// chapters, else the book's audio chapter list when it is for the same narration.
    static func make(audio: LocalAudio, lists: Chapters.Lists?) -> AudioPlace {
        let total = audio.totalSeconds
        guard let lists, !lists.text.isEmpty else { return AudioPlace(total: total) }
        let seconds = Int(total.rounded())
        if audio.chapters.count >= 2 {
            let own = audio.chapters.map { Chapters.AudioChapter(title: $0.title, startSeconds: Int($0.start.rounded())) }
            return AudioPlace(total: total, chapters: Chapters.merge(.init(text: lists.text, audio: own, audioSeconds: seconds)))
        }
        if !lists.audio.isEmpty, Chapters.sameAudioEdition(book: lists.audioSeconds, listener: seconds) {
            return AudioPlace(total: total, chapters: Chapters.merge(lists))
        }
        return AudioPlace(total: total)
    }

    /// True when chapters pin the audio to the text (not just plain time).
    var followsChapters: Bool { anchors.count > 2 }

    func percent(at seconds: Double) -> Double { Chapters.clamp(exactPercent(at: seconds)) }

    /// The same, not rounded to the hundredth a saved percent has: that is several words.
    func exactPercent(at seconds: Double) -> Double {
        let t = min(max(0, seconds), total)
        for (a, b) in zip(anchors, anchors.dropFirst()) where t <= b.seconds {
            let span = b.seconds - a.seconds
            guard span > 0 else { return b.percent }
            return a.percent + (t - a.seconds) / span * (b.percent - a.percent)
        }
        return 100
    }

    func seconds(atPercent percent: Double) -> Double {
        let p = min(100, max(0, percent))
        guard p > 0 else { return 0 }
        for (a, b) in zip(anchors, anchors.dropFirst()) where p <= b.percent && b.percent > a.percent {
            guard p > a.percent else { return a.seconds }
            return a.seconds + (p - a.percent) / (b.percent - a.percent) * (b.seconds - a.seconds)
        }
        return total
    }
}

/// Tells listening from skipping around, so a peek at the last chapter doesn't move the
/// listener's place, shelf percent or spoiler gate (progress only ever syncs forward, so a
/// synced peek could never be undone). The audiobook's version of `BrowsingGuard`.
///
/// A jump (the slider, a chapter in the list) further than `jumpThreshold` points from the
/// listener's place starts skipping. It ends when they come back near their place, or have
/// listened `secondsToSettle` in the new one, which means they're listening there now.
struct ListeningGuard: Equatable {
    var jumpThreshold = 2.0
    var secondsToSettle = 30.0
    private(set) var heardSinceJump: Double?

    var isSkipping: Bool { heardSinceJump != nil }

    /// Records a jump and says whether the new spot counts as the listener's place.
    mutating func jumped(to percent: Double, place: Double) -> Bool {
        let near = abs(percent - place) <= jumpThreshold
        heardSinceJump = near ? nil : 0
        return near
    }

    /// Records `seconds` of listening and says whether the spot counts as their place.
    mutating func heard(_ seconds: Double, at percent: Double, place: Double) -> Bool {
        guard let heard = heardSinceJump else { return true }
        if abs(percent - place) <= jumpThreshold || heard + seconds >= secondsToSettle {
            heardSinceJump = nil
            return true
        }
        heardSinceJump = heard + max(0, seconds)
        return false
    }
}

/// Stops playback after a while, for listening in bed.
enum SleepTimer: Equatable, Hashable {
    case off
    case minutes(Int)
    case endOfChapter

    static let minuteChoices = [5, 10, 15, 30, 45, 60]

    /// The last seconds fade out rather than stopping dead.
    static let fadeSeconds = 10.0

    /// How loud the last `fadeSeconds` are, 0 to 1.
    static func volume(remaining: Double) -> Float {
        Float(min(1, max(0, remaining / fadeSeconds)))
    }

    var label: String {
        switch self {
        case .off: "Off"
        case .minutes(let m): m == 60 ? "1 hour" : "\(m) minutes"
        case .endOfChapter: "End of chapter"
        }
    }
}

/// After a pause, playback picks up a little earlier, so the listener has the thread again.
enum SmartRewind {
    static func seconds(pausedFor gap: TimeInterval) -> Double {
        switch gap {
        case ..<60: 0
        case ..<600: 5
        case ..<3600: 15
        default: 30
        }
    }
}

/// How fast the narration plays.
enum PlaybackSpeed {
    static let choices: [Double] = [0.75, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
    static let range: ClosedRange<Double> = 0.5 ... 3.0

    static func clamp(_ rate: Double) -> Double {
        guard rate.isFinite else { return 1 }
        return (min(range.upperBound, max(range.lowerBound, rate)) * 100).rounded() / 100
    }

    /// "1×", "1.25×".
    static func label(_ rate: Double) -> String {
        var text = String(format: "%.2f", rate)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return "\(text)\u{00D7}"
    }
}

/// Which files are audiobooks, their playing order, and chapter names from file names.
enum AudioFiles {
    /// What the player can open. Audible's AAX and Apple Books purchases are locked and refused at import.
    static let extensions: Set<String> = ["m4b", "m4a", "mp3", "aac", "flac", "wav"]

    static func isAudio(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    /// "Part 2" before "Part 10": the order a person would number them in.
    static func sorted(_ urls: [URL]) -> [URL] {
        urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Chapter names for a book that is one file per part, from the files' names: what the
    /// names share is dropped ("Dune - 03 - The Storm" becomes "The Storm"), and so is a
    /// leading track number. A name that is only a number becomes "Track 3", never
    /// "Chapter 3": a file is not always a chapter.
    static func chapterTitles(fileNames: [String]) -> [String] {
        let stems = fileNames.map { ($0 as NSString).deletingPathExtension }
        let prefix = stems.count > 1 ? commonPrefix(stems) : ""
        return stems.enumerated().map { index, stem in
            var name = String(stem.dropFirst(prefix.count))
            name = name.replacingOccurrences(of: "_", with: " ")
            // "03 - The Storm", "03. The Storm", "3 The Storm"
            if let match = name.range(of: #"^\s*\d{1,4}\s*[-.:)\]]*\s*"#, options: .regularExpression) {
                let rest = String(name[match.upperBound...])
                name = rest
            }
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " -.:_"))
            return name.isEmpty ? "Track \(index + 1)" : name
        }
    }

    /// The book's name in front of every file name, when it is set off by a dash or the like
    /// ("Dune - 01", "Dune - 02" share "Dune - "). Words the names merely have in common
    /// ("Part One", "Part Two") are part of the chapter names and stay.
    static func commonPrefix(_ names: [String]) -> String {
        guard var prefix = names.first else { return "" }
        for name in names.dropFirst() {
            prefix = String(zip(prefix, name).prefix { $0 == $1 }.map(\.0))
            if prefix.isEmpty { return "" }
        }
        // Never cut inside a number or a word ("Dune - 0" from "01" and "02").
        while let last = prefix.last, last.isNumber || last.isLetter { prefix.removeLast() }
        guard let last = prefix.trimmingCharacters(in: .whitespaces).last, "-_:|\u{2013}\u{2014}".contains(last) else { return "" }
        return prefix
    }

    /// The book's name from a file or folder name: "Dune (Unabridged) [2021]" becomes "Dune".
    static func bookTitle(from name: String) -> String {
        // Only a real audio extension is dropped: a folder called "Vol. 2" keeps its name.
        let hasExtension = extensions.contains((name as NSString).pathExtension.lowercased())
        var title = (hasExtension ? (name as NSString).deletingPathExtension : name).replacingOccurrences(of: "_", with: " ")
        title = title.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " -."))
        return title.isEmpty ? name : title
    }
}
