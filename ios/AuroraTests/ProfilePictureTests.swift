import SwiftUI
import XCTest
@testable import Aurora

/// Mirrors src/domain/profile-picture.test.ts: the same file names, the same starters.
final class ProfilePictureTests: XCTestCase {
    private let folder = "https://x.supabase.co/storage/v1/object/public/avatars/1c1d5f0e-0000-4000-8000-000000000001/"

    func testEveryDrawingAndColorIsReadBackFromItsFileName() {
        for drawing in ProfilePicture.Drawing.allCases {
            for tint in ProfilePicture.Tint.allCases {
                let picture = ProfilePicture(drawing: drawing, tint: tint)
                XCTAssertEqual(ProfilePicture.kind(of: folder + picture.fileName(now: 1766620800000)), .ready(picture))
            }
        }
    }

    func testTellsAPhotoABookplateAndNoPictureApart() {
        XCTAssertEqual(ProfilePicture.kind(of: nil), .none)
        XCTAssertEqual(ProfilePicture.kind(of: ""), .none)
        XCTAssertEqual(ProfilePicture.kind(of: folder + "1766620800000.jpg"), .photo)
        XCTAssertEqual(ProfilePicture.kind(of: folder + ProfilePicture.bookplateFileName(now: 5)), .bookplate)
        // A drawing only a newer app knows is still a picture.
        XCTAssertEqual(ProfilePicture.kind(of: folder + "ready-unicorn-teal-5.png"), .photo)
        XCTAssertEqual(ProfilePicture.kind(of: folder + "ready-cat-teal-.png"), .photo)
    }

    func testABookplateTakesThePicturesPlaceOnlyWhenItIsThePictureOrThereIsNone() {
        XCTAssertTrue(ProfilePicture.bookplateIsPicture(nil))
        XCTAssertTrue(ProfilePicture.bookplateIsPicture(folder + "bookplate-5.png"))
        XCTAssertFalse(ProfilePicture.bookplateIsPicture(folder + "5.jpg"))
        XCTAssertFalse(ProfilePicture.bookplateIsPicture(folder + "ready-cat-teal-5.png"))
    }

    func testANewMemberStartsWithTheSamePictureOnTheWebsite() {
        // The website's test checks these same ones.
        XCTAssertEqual(ProfilePicture.starter(userId: "1c1d5f0e-0000-4000-8000-000000000001"), ProfilePicture(drawing: .stack, tint: .plum))
        XCTAssertEqual(ProfilePicture.starter(userId: "7b0c4c7e-93a5-4c3e-9f0e-2f6f4f0b7a11"), ProfilePicture(drawing: .cat, tint: .ink))
        // Swift writes ids in capitals.
        XCTAssertEqual(ProfilePicture.starter(userId: "F2A9A3D4-5B6C-4D7E-8F90-A1B2C3D4E5F6"), ProfilePicture(drawing: .worm, tint: .brick))
    }

    func testEveryLayerDrawsInAColorWeHave() {
        for drawing in ProfilePicture.Drawing.allCases {
            let picture = ProfilePicture(drawing: drawing, tint: .teal)
            XCTAssertFalse(picture.layers.isEmpty, drawing.rawValue)
            for layer in picture.layers {
                XCTAssertFalse(Path(drawing: layer.d).isEmpty, "\(drawing.rawValue): \(layer.d)")
                XCTAssertTrue(layer.fill != nil || layer.stroke != nil)
                for paint in [layer.fill, layer.stroke].compactMap({ $0 }) {
                    XCTAssertTrue(picture.hex(paint).hasPrefix("#"), "\(drawing.rawValue): \(paint)")
                }
            }
        }
    }

    /// What gets uploaded: a PNG 512 pixels across, painted to its corners in the picked color.
    @MainActor func testMakesTheSavedImage() throws {
        let file = try XCTUnwrap(PictureFile.ready(ProfilePicture(drawing: .cat, tint: .teal)))
        XCTAssertEqual(ProfilePicture.kind(of: folder + file.name), .ready(ProfilePicture(drawing: .cat, tint: .teal)))
        XCTAssertEqual(file.contentType, "image/png")
        let image = try XCTUnwrap(UIImage(data: file.data)?.cgImage)
        XCTAssertEqual(image.width, 512)
        XCTAssertEqual(image.height, 512)
        try assertPixel(image, x: 3, y: 3, is: ProfilePicture.Tint.teal.backHex)
        XCTAssertGreaterThan(try colors(in: image).count, 3, "the cat is missing")
        XCTAssertLessThan(file.data.count, 300_000)
    }

    @MainActor func testMakesABookplateIntoAPicture() throws {
        for frame in Bookplate.Frame.allCases {
            let file = try XCTUnwrap(PictureFile.bookplate(Bookplate(frame: frame, ink: .navy, motif: .cat, initials: "CA")))
            XCTAssertEqual(ProfilePicture.kind(of: folder + file.name), .bookplate)
            let image = try XCTUnwrap(UIImage(data: file.data)?.cgImage)
            XCTAssertEqual(image.width, 512)
            try assertPixel(image, x: 3, y: 3, is: Bookplate.paperHex)
            XCTAssertGreaterThan(try colors(in: image).count, 1, "\(frame) is missing")
        }
    }

    @MainActor func testAnEmptyDrawingIsDrawnAgainAndNeverSaved() throws {
        let black = plain(.black), picture = try XCTUnwrap(UIImage(data: XCTUnwrap(PictureFile.ready(ProfilePicture(drawing: .cat, tint: .ink))).data))
        var draws = 0
        // Empty once: the second one counts.
        XCTAssertNotNil(PictureFile.drawing { draws += 1; return draws == 1 ? black : picture })
        XCTAssertEqual(draws, 2)
        // Fine at once: drawn once.
        draws = 0
        XCTAssertNotNil(PictureFile.drawing { draws += 1; return picture })
        XCTAssertEqual(draws, 1)
        // Empty, or no image at all, both times: nothing to save.
        XCTAssertNil(PictureFile.drawing { black })
        XCTAssertNil(PictureFile.drawing { nil })
    }

    @MainActor func testOnlyAnEmptyImageCountsAsEmpty() throws {
        for color in [UIColor.black, .white, .clear, UIColor(hex: Bookplate.paperHex)] {
            XCTAssertTrue(try XCTUnwrap(plain(color).cgImage).isOneColor, "\(color)")
        }
        // The faintest pairs of colors are among these.
        for drawing in ProfilePicture.Drawing.allCases {
            XCTAssertNotNil(PictureFile.ready(ProfilePicture(drawing: drawing, tint: .ink)), drawing.rawValue)
        }
        for tint in ProfilePicture.Tint.allCases {
            XCTAssertNotNil(PictureFile.ready(ProfilePicture(drawing: .moon, tint: tint)), tint.rawValue)
        }
    }

    private func plain(_ color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
        }
    }

    // MARK: Reading an image

    private func pixels(of image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                                  bytesPerRow: image.width * 4, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }

    private func assertPixel(_ image: CGImage, x: Int, y: Int, is hex: String, line: UInt = #line) throws {
        let bytes = try pixels(of: image)
        let at = (y * image.width + x) * 4
        let wanted = try XCTUnwrap(Int(hex.dropFirst(), radix: 16))
        for (i, shift) in [16, 8, 0].enumerated() {
            XCTAssertEqual(Int(bytes[at + i]), (wanted >> shift) & 0xff, accuracy: 3, "\(hex)", line: line)
        }
    }

    /// The colors that cover at least a hundredth of the image.
    private func colors(in image: CGImage) throws -> [Int: Int] {
        let bytes = try pixels(of: image)
        var counts: [Int: Int] = [:]
        for at in stride(from: 0, to: bytes.count, by: 4) {
            counts[Int(bytes[at]) << 16 | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]), default: 0] += 1
        }
        return counts.filter { $0.value > image.width * image.height / 100 }
    }
}
