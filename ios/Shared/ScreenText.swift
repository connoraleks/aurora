import CoreGraphics
import Vision

/// Reading the text of a player screenshot on the phone with Vision, for the log sheet's
/// "Fill in from a screenshot", a screenshot shared to Book Worms and the "Log Audible Screenshot"
/// Shortcuts action. Nothing is uploaded.
enum ScreenText {
    /// Text lines top to bottom, recognised on the device.
    static func recognize(in image: CGImage) async -> String {
        await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: image)
            try? handler.perform([request])
            var boxes = (request.results ?? []).compactMap { o -> (box: CGRect, text: String)? in
                o.topCandidates(1).first.map { (o.boundingBox, $0.string) }
            }
            // A whole-screen pass can garble a small time ("- 22:09" as "- 22:0ął", or "OLZZ-"
            // on the unfolded Duo); reading just that box, with some margin, gets it right.
            for i in PlayerScreenshot.boxesToReread(boxes) {
                let b = boxes[i].box
                let roi = b.insetBy(dx: -b.width * 0.5, dy: -b.height * 0.5)
                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                let closer = VNRecognizeTextRequest()
                closer.recognitionLevel = .accurate
                closer.usesLanguageCorrection = false
                closer.regionOfInterest = roi
                try? handler.perform([closer])
                if let better = closer.results?.compactMap({ $0.topCandidates(1).first?.string })
                    .first(where: { $0.contains(":") && !PlayerScreenshot.needsCloserLook($0) })
                {
                    boxes[i].text = better
                }
            }
            return PlayerScreenshot.lines(from: boxes)
        }.value
    }
}
