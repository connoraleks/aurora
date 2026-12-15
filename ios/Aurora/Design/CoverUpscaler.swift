import CoreImage
import CoreMedia
import CoreVideo
import UIKit
import VideoToolbox

/// Sharpens small covers on the phone when they're drawn big (widgets, the book page, the
/// reader's full-screen cover), with Apple's built-in super-resolution (iOS 26+).
///
/// Used only after the website found no bigger copy of the same art (LargeCoverArt), e.g.
/// an edition whose cover exists nowhere above 331x500. The full-quality scaler (4x) is used
/// when its model is already on the phone; otherwise the low-latency scaler, which needs no
/// download. Older iOS, or a phone without either: the cover is drawn as it is.
enum CoverUpscaler {
    /// Covers shorter than this (pixels) are worth sharpening.
    static let smallHeight = 700

    /// Whether a cover this tall, drawn at up to `maxPixels`, should be upscaled.
    static func shouldUpscale(pixelHeight: Int, maxPixels: Int) -> Bool {
        pixelHeight > 0 && pixelHeight < smallHeight && maxPixels >= pixelHeight * 3 / 2
    }

    static func upscale(_ image: UIImage) async -> UIImage? {
        #if targetEnvironment(simulator)
        // The super-resolution API exists only on real devices.
        return nil
        #else
        guard #available(iOS 26.0, *), let cgImage = image.cgImage else { return nil }
        guard let result = await SuperResolution.shared.upscale(cgImage) else { return nil }
        return UIImage(cgImage: result)
        #endif
    }
}

#if !targetEnvironment(simulator)

/// One cover at a time: the scaler holds GPU memory while a session is open.
@available(iOS 26.0, *)
actor SuperResolution {
    static let shared = SuperResolution()

    private let context = CIContext(options: [.cacheIntermediates: false])
    private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    func upscale(_ source: CGImage) async -> CGImage? {
        // The scalers want even sizes; a 1px stretch doesn't show.
        let width = source.width + source.width % 2
        let height = source.height + source.height % 2

        let configuration: any VTFrameProcessorConfiguration
        let scale: Float
        var full = false
        if VTSuperResolutionScalerConfiguration.isSupported,
           VTSuperResolutionScalerConfiguration.supportedScaleFactors.contains(4),
           let config = VTSuperResolutionScalerConfiguration(
               frameWidth: width, frameHeight: height, scaleFactor: 4, inputType: .image,
               usePrecomputedFlow: false, qualityPrioritization: .normal, revision: .revision1
           ),
           config.configurationModelStatus == .ready
        {
            configuration = config
            scale = 4
            full = true
        } else if VTLowLatencySuperResolutionScalerConfiguration.isSupported,
                  let best = VTLowLatencySuperResolutionScalerConfiguration
                      .supportedScaleFactors(frameWidth: width, frameHeight: height)
                      .filter({ $0 >= 2 && $0 <= 4 }).max()
        {
            configuration = VTLowLatencySuperResolutionScalerConfiguration(frameWidth: width, frameHeight: height, scaleFactor: best)
            scale = best
        } else {
            return nil
        }

        let outWidth = Int((Float(width) * scale).rounded())
        let outHeight = Int((Float(height) * scale).rounded())
        guard let input = Self.pixelBuffer(configuration.sourcePixelBufferAttributes, width: width, height: height),
              let output = Self.pixelBuffer(configuration.destinationPixelBufferAttributes, width: outWidth, height: outHeight)
        else { return nil }

        // Draw the cover into the scaler's input buffer.
        let image = CIImage(cgImage: source).transformed(by: CGAffineTransform(
            scaleX: CGFloat(width) / CGFloat(source.width), y: CGFloat(height) / CGFloat(source.height)
        ))
        context.render(image, to: input, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: sRGB)

        guard let sourceFrame = VTFrameProcessorFrame(buffer: input, presentationTimeStamp: .zero),
              let destinationFrame = VTFrameProcessorFrame(buffer: output, presentationTimeStamp: .zero)
        else { return nil }
        let parameters: any VTFrameProcessorParameters
        if full {
            guard let p = VTSuperResolutionScalerParameters(
                sourceFrame: sourceFrame, previousFrame: nil, previousOutputFrame: nil, opticalFlow: nil,
                submissionMode: .random, destinationFrame: destinationFrame
            ) else { return nil }
            parameters = p
        } else {
            parameters = VTLowLatencySuperResolutionScalerParameters(sourceFrame: sourceFrame, destinationFrame: destinationFrame)
        }

        let processor = VTFrameProcessor()
        do {
            // Loads the model: can take longer than a frame, so never on the main thread.
            try processor.startSession(configuration: configuration)
            defer { processor.endSession() }
            // The completion-handler form: `try await process(parameters:)` picks the lazy
            // AsyncSequence overload, which never runs and leaves a black frame.
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                processor.process(parameters: parameters) { _, error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                }
            }
        } catch {
            return nil
        }

        let result = CIImage(cvPixelBuffer: output, options: [.colorSpace: sRGB])
        return context.createCGImage(result, from: result.extent, format: .RGBA8, colorSpace: sRGB)
    }

    /// An IOSurface-backed buffer with the scaler's attributes at this size.
    private static func pixelBuffer(_ attributes: [String: any Sendable], width: Int, height: Int) -> CVPixelBuffer? {
        var attrs: [String: Any] = attributes
        attrs[kCVPixelBufferWidthKey as String] = width
        attrs[kCVPixelBufferHeightKey as String] = height
        if attrs[kCVPixelBufferIOSurfacePropertiesKey as String] == nil {
            attrs[kCVPixelBufferIOSurfacePropertiesKey as String] = [String: Any]()
        }
        let formatValue = attrs[kCVPixelBufferPixelFormatTypeKey as String]
        let format = (formatValue as? NSNumber)?.uint32Value
            ?? (formatValue as? [NSNumber])?.first?.uint32Value
            ?? kCVPixelFormatType_64RGBAHalf
        attrs[kCVPixelBufferPixelFormatTypeKey as String] = format
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, format, attrs as CFDictionary, &buffer)
        return status == kCVReturnSuccess ? buffer : nil
    }
}
#endif
