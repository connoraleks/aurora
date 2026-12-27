import AVFoundation

/// One file of a clubmate's audiobook, for iOS's player to play straight from their computer. The
/// player asks for stretches of it, and gets them from `RemoteFile`: nothing is downloaded.
///
/// Whoever uses `asset` keeps this for as long: the asset doesn't.
final class RemoteAudio: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    let asset: AVURLAsset
    private let file: RemoteFile
    private let isMP3: Bool
    /// Each request waits for its own bytes, so they don't stand in one line.
    private let queue = DispatchQueue(label: "borrowed.audio", qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    private var failure: Error?

    /// How much is handed over at once.
    private static let piece: Int64 = 256 << 10
    /// The player asks for everything to the end. After this much of it, it gets a piece a second:
    /// several times what it plays, without the whole book being fetched for one chapter.
    private static let ahead: Int64 = 4 << 20

    init(_ file: RemoteFile) {
        self.file = file
        isMP3 = file.ext == "mp3"
        // A scheme of our own, or iOS would fetch it by itself.
        let url = URL(string: "bookworms-borrowed://book/\(file.number).\(file.ext == "m4b" ? "m4a" : file.ext)")!
        // An MP3's exact length takes reading all of it.
        asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: !isMP3])
        super.init()
        asset.resourceLoader.setDelegate(self, queue: queue)
    }

    /// Why the last stretch didn't come.
    var problem: Error? { lock.withLock { failure } }

    private var type: String {
        switch file.ext {
        case "mp3": AVFileType.mp3.rawValue
        case "wav": AVFileType.wav.rawValue
        case "aac": "public.aac-audio"
        case "flac": "org.xiph.flac"
        default: AVFileType.m4a.rawValue
        }
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        if let about = request.contentInformationRequest {
            about.contentType = type
            about.contentLength = file.size
            about.isByteRangeAccessSupported = true
        }
        guard let wanted = request.dataRequest else {
            request.finishLoading()
            return true
        }
        queue.async { [self] in hand(over: wanted, for: request) }
        return true
    }

    private func hand(over wanted: AVAssetResourceLoadingDataRequest, for request: AVAssetResourceLoadingRequest) {
        let start = wanted.requestedOffset
        let end = wanted.requestsAllDataToEndOfResource ? file.size : min(file.size, start + Int64(wanted.requestedLength))
        var at = start
        do {
            while at < end {
                if at - start >= Self.ahead { Thread.sleep(forTimeInterval: 1) }
                if request.isCancelled { return }
                let data = try file.read(at ..< min(end, at + Self.piece))
                if request.isCancelled { return }
                wanted.respond(with: data)
                at += Int64(data.count)
            }
            request.finishLoading()
        } catch {
            lock.withLock { failure = error }
            if !request.isCancelled { request.finishLoading(with: error) }
        }
    }
}
