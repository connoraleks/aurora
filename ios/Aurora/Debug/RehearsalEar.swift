#if DEBUG
import AVFoundation

/// Stands in for Audible where there is no screen sharing (the simulator), to try the
/// listening version of reading along:
/// `-readAlongEar words` reads the book's own words out from the page on screen, a few a
/// second (`-readAlongEndsAfter <seconds>` ends the sharing); `-readAlongEar <path>` plays a sound file through the real speech-to-text.
@MainActor
final class RehearsalEar: NarrationEar {
    var onEvent: ((NarrationEarEvent) -> Void)?

    static var argument: String? { UserDefaults.standard.string(forKey: "readAlongEar") }
    static var isAsked: Bool { argument != nil }

    private let text: () async -> String
    private var task: Task<Void, Never>?
    private var transcriber: AnyObject?

    func newSound() -> [VoiceFrame]? {
        guard #available(iOS 26.0, *) else { return nil }
        return (transcriber as? NarrationTranscriber)?.newSound()
    }

    /// `text` is the book's, from the page on screen.
    init(text: @escaping () async -> String) {
        self.text = text
    }

    func start() {
        task = Task {
            if let path = Self.argument, path != "words" {
                await play(path)
            } else {
                await speak()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func speak() async {
        let words = await text().split(whereSeparator: \.isWhitespace).map(String.init)
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled else { return }
        onEvent?(.started)
        let rate = max(1, UserDefaults.standard.double(forKey: "readAlongRate"))
        let endsAfter = UserDefaults.standard.double(forKey: "readAlongEndsAfter")
        let began = Date.now
        for start in stride(from: 0, to: words.count, by: 12) {
            let sentence = words[start ..< min(words.count, start + 12)]
            for end in 1 ... sentence.count {
                try? await Task.sleep(for: .seconds(0.4 / rate))
                guard !Task.isCancelled else { return }
                onEvent?(.heard(sentence.prefix(end).joined(separator: " "), isFinal: false))
            }
            onEvent?(.heard(sentence.joined(separator: " ") + " ", isFinal: true))
            if endsAfter > 0, Date.now.timeIntervalSince(began) > endsAfter {
                onEvent?(.ended("Screen sharing ended."))
                return
            }
        }
    }

    private func play(_ path: String) async {
        guard #available(iOS 26.0, *), let file = try? AVAudioFile(forReading: URL(filePath: path)) else {
            onEvent?(.ended("No rehearsal sound."))
            return
        }
        let transcriber = NarrationTranscriber()
        self.transcriber = transcriber
        do {
            try await transcriber.start(language: "en") { [weak self] text, isFinal, spokenAt in
                self?.onEvent?(.heard(text, isFinal: isFinal, spokenAt: spokenAt))
            } onFailure: { [weak self] in self?.onEvent?(.ended($0)) }
        } catch {
            onEvent?(.ended(error.localizedDescription))
            return
        }
        onEvent?(.started)
        let chunk = AVAudioFrameCount(file.processingFormat.sampleRate / 50)
        while !Task.isCancelled,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk),
              (try? file.read(into: buffer, frameCount: chunk)) != nil, buffer.frameLength > 0
        {
            transcriber.feed(buffer)
            try? await Task.sleep(for: .milliseconds(20))
        }
        transcriber.stop()
    }
}
#endif
