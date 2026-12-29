import AVFoundation
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit // Not in the simulator's SDK.
#endif

/// The ways this device can hear an audiobook playing in another app.
@MainActor
enum NarrationEars {
    /// iOS 27 can share the phone's sound with an app the person picks (as part of sharing
    /// the screen), and Apple's speech-to-text turns it into words on the phone.
    static var deviceCanListen: Bool {
        #if DEBUG
        if RehearsalEar.isAsked { return true }
        #endif
        #if canImport(ScreenCaptureKit)
        if #available(iOS 27.0, *) {
            return SCContentSharingPicker.shared.isAvailable && NarrationTranscriber.isAvailable
        }
        #endif
        return false
    }

    /// The device can, and Listening hasn't been switched off (`ListeningSwitch`).
    static var canListen: Bool { deviceCanListen && ListeningSwitch.isOn }

    /// `language` is the book's, worked out once listening starts.
    static func make(language: @escaping () async -> String?) -> NarrationEar? {
        #if canImport(ScreenCaptureKit)
        if #available(iOS 27.0, *) { return SharedSoundEar(language: language) }
        #endif
        return nil
    }
}

#if canImport(ScreenCaptureKit)

/// Hears what's playing on the phone through iOS's screen sharing. iOS asks every time and
/// shows that sharing is on; there is no sound without the screen, so the pictures are thrown
/// away unread. The sound is turned into words as it arrives and never kept or sent.
@available(iOS 27.0, *)
@MainActor
final class SharedSoundEar: NSObject, NarrationEar {
    var onEvent: ((NarrationEarEvent) -> Void)?

    func newSound() -> [VoiceFrame]? { transcriber.newSound() }
    /// The sound is caught before it goes out to the headphones.
    private(set) var soundDelay: TimeInterval = 0

    private let language: () async -> String?
    private var stream: SCStream?
    private var isStopped = false
    private let audioQueue = DispatchQueue(label: "read-along.audio")
    private let videoQueue = DispatchQueue(label: "read-along.video")
    private nonisolated let transcriber = NarrationTranscriber()

    init(language: @escaping () async -> String?) {
        self.language = language
        super.init()
    }

    func start() {
        Task {
            do {
                // Before iOS asks: a first-time download would leave them sharing for nothing.
                try await transcriber.start(language: await language()) { [weak self] text, isFinal, spokenAt in
                    guard let self, !isStopped else { return }
                    // Now and then, since headphones come and go.
                    if isFinal { soundDelay = Self.headphoneDelay }
                    onEvent?(.heard(text, isFinal: isFinal, spokenAt: spokenAt))
                } onFailure: { [weak self] reason in
                    self?.end(reason)
                }
            } catch let error as NarrationTranscriber.Unavailable {
                return end(error.errorDescription, forGood: error.isForGood)
            } catch {
                return end("Speech-to-text couldn't get ready. Check your connection and try again.")
            }
            guard !isStopped else { return transcriber.stop() }
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.add(self)
            picker.isActive = true
            picker.present()
        }
    }

    private static var headphoneDelay: TimeInterval {
        min(max(0, AVAudioSession.sharedInstance().outputLatency), 0.6)
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        onEvent = nil
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        let stream = stream
        self.stream = nil
        Task { try? await stream?.stopCapture() }
        transcriber.stop()
    }

    /// It's over without being asked to stop.
    private func end(_ reason: String?, forGood: Bool = false) {
        guard !isStopped else { return }
        let onEvent = onEvent
        stop()
        if forGood, let reason { onEvent?(.unavailable(reason)) } else { onEvent?(.ended(reason)) }
    }

    private func begin(_ filter: SCContentFilter) async {
        guard !isStopped else { return }
        // Sharing something else instead (iOS offers that while it's on).
        if let old = stream {
            stream = nil
            try? await old.stopCapture()
        }
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        let new = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            // The stream wants somewhere to put the pictures too.
            try new.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
            try new.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
            stream = new
            try await new.startCapture()
        } catch {
            return end("Screen sharing couldn't start.")
        }
        guard !isStopped else {
            try? await new.stopCapture()
            return
        }
        soundDelay = Self.headphoneDelay
        onEvent?(.started)
    }
}

@available(iOS 27.0, *)
extension SharedSoundEar: SCContentSharingPickerObserver {
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in
            // Called off while already sharing changes nothing.
            if self.stream == nil { self.end(nil) }
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        nonisolated(unsafe) let filter = filter
        Task { @MainActor in await self.begin(filter) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        Task { @MainActor in self.end("Screen sharing couldn't start.") }
    }
}

@available(iOS 27.0, *)
extension SharedSoundEar: SCStreamDelegate, SCStreamOutput {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        let stopped = ObjectIdentifier(stream)
        Task { @MainActor in
            guard let current = self.stream, ObjectIdentifier(current) == stopped else { return }
            self.stream = nil
            self.end("Screen sharing ended.")
        }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, let buffer = AVAudioPCMBuffer.copy(of: sampleBuffer) else { return }
        transcriber.feed(buffer)
    }
}

private extension AVAudioPCMBuffer {
    /// The captured sound as plain, non-interleaved Float32.
    static func copy(of sample: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let description = sample.formatDescription else { return nil }
        let source = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = AVAudioFrameCount(sample.numSamples)
        guard frames > 0, let raw = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: frames) else { return nil }
        raw.frameLength = frames
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames), into: raw.mutableAudioBufferList) == noErr
        else { return nil }
        if source.commonFormat == .pcmFormatFloat32, !source.isInterleaved { return raw }
        guard let plain = AVAudioFormat(standardFormatWithSampleRate: source.sampleRate, channels: source.channelCount),
              let converter = AVAudioConverter(from: source, to: plain),
              let out = AVAudioPCMBuffer(pcmFormat: plain, frameCapacity: frames),
              (try? converter.convert(to: out, from: raw)) != nil else { return nil }
        return out
    }
}

#endif
