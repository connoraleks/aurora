import AVFoundation
import Speech

/// Apple's on-device speech-to-text, for hearing an audiobook. The sound goes straight
/// through it; only the words come out, and they're held in memory only.
@available(iOS 26.0, *)
final class NarrationTranscriber: @unchecked Sendable {
    struct Unavailable: LocalizedError {
        var errorDescription: String?
        /// Trying again wouldn't help.
        var isForGood = false
    }

    /// Everything below is touched on this queue only.
    private let queue = DispatchQueue(label: "read-along.transcriber")
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var converter: AVAudioConverter?
    private var format: AVAudioFormat?
    private var analyzer: SpeechAnalyzer?
    private var results: Task<Void, Never>?
    private var meter: VoiceMeter?
    private var sound: [VoiceFrame] = []

    /// How loud the sound was, since the last time this was asked (see `VoiceFrame`).
    func newSound() -> [VoiceFrame] {
        queue.sync {
            defer { sound = [] }
            return sound
        }
    }

    static var isAvailable: Bool { SpeechTranscriber.isAvailable }

    /// Gets ready to hear `language` (the book's, see `ReadAlongBook.language`), downloading Apple's
    /// speech model the first time. Words then arrive in `onText` (with whether they're
    /// settled, and how many seconds of sound they cover), in order, on the main queue; `onFailure` says why it gave up.
    func start(
        language: String?,
        onText: @escaping @MainActor (String, Bool, TimeInterval?) -> Void,
        onFailure: @escaping @MainActor (String) -> Void
    ) async throws {
        guard SpeechTranscriber.isAvailable else {
            throw Unavailable(errorDescription: "Listening needs Apple's speech-to-text, which this device doesn't have.", isForGood: true)
        }
        guard let locale = await Self.locale(for: language) else {
            throw Unavailable(errorDescription: "Listening doesn't know this book's language yet.", isForGood: true)
        }
        let module = SpeechTranscriber(locale: locale, preset: .timeIndexedProgressiveTranscription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw Unavailable(errorDescription: "Speech-to-text couldn't start. Try again in a moment.")
        }
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(400))
        let analyzer = SpeechAnalyzer(modules: [module])
        try await analyzer.prepareToAnalyze(in: format)
        try await analyzer.start(inputSequence: stream)
        let results = Task {
            do {
                for try await result in module.results {
                    let text = String(result.text.characters)
                    let isFinal = result.isFinal
                    // Settled text has a time for each word; a guess has one for all of it, which
                    // runs on past its last word to the newest sound (`NarrationFollower` knows).
                    let end = result.text.runs.last { $0.audioTimeRange != nil }?.audioTimeRange?.end.seconds
                    let spokenAt = end.flatMap { $0.isFinite ? $0 : nil }
                    DispatchQueue.main.async { MainActor.assumeIsolated { onText(text, isFinal, spokenAt) } }
                }
            } catch is CancellationError {
            } catch {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { onFailure("Speech-to-text stopped. Start listening again to carry on.") }
                }
            }
        }
        queue.sync {
            self.format = format
            self.continuation = continuation
            self.analyzer = analyzer
            self.results = results
        }
    }

    /// Sound in, from any thread. Nothing is kept.
    func feed(_ buffer: AVAudioPCMBuffer) {
        nonisolated(unsafe) let buffer = buffer
        queue.async { [self] in
            guard let format, let continuation else { return }
            if converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: format)
                converter?.primeMethod = .none
            }
            guard let converter else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var used = false
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if used {
                    status.pointee = .noDataNow
                    return nil
                }
                used = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, out.frameLength > 0 else { return }
            if meter == nil { meter = VoiceMeter(sampleRate: format.sampleRate) }
            sound += meter?.add(Self.samples(of: out)) ?? []
            continuation.yield(AnalyzerInput(buffer: out))
        }
    }

    /// The first channel's samples, -1 to 1.
    private static func samples(of buffer: AVAudioPCMBuffer) -> [Float] {
        let places = stride(from: 0, to: Int(buffer.frameLength) * buffer.stride, by: buffer.stride)
        if let samples = buffer.floatChannelData?[0] { return places.map { samples[$0] } }
        if let samples = buffer.int16ChannelData?[0] { return places.map { Float(samples[$0]) / 32768 } }
        // Silence, so the time still counts.
        return Array(repeating: 0, count: Int(buffer.frameLength))
    }

    func stop() {
        let (analyzer, results) = queue.sync { () -> (SpeechAnalyzer?, Task<Void, Never>?) in
            defer {
                self.analyzer = nil
                self.results = nil
                converter = nil
                format = nil
            }
            continuation?.finish()
            continuation = nil
            return (self.analyzer, self.results)
        }
        Task {
            await analyzer?.cancelAndFinishNow()
            results?.cancel()
        }
    }

    /// The book's language as spoken where this phone is ("en" on a British phone is British
    /// English), or anywhere it's known; American English for a book that doesn't say.
    private static func locale(for language: String?) async -> Locale? {
        let tag = language?.trimmingCharacters(in: .whitespaces) ?? ""
        let book = Locale(identifier: tag.isEmpty || tag.lowercased() == "und" ? "en-US" : tag)
        let code = book.language.languageCode
        let wanted = tag.isEmpty || book.language.region == nil && code == Locale.current.language.languageCode ? [Locale.current, book] : [book]
        for locale in wanted where locale.language.languageCode == code {
            if let found = await SpeechTranscriber.supportedLocale(equivalentTo: locale) { return found }
        }
        return await SpeechTranscriber.supportedLocales.first { $0.language.languageCode == code }
    }
}
