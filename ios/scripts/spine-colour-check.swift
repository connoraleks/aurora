// Checks the bookshelf widget's spine colours against real covers, on a Mac:
//
//   swiftc ios/Shared/SpineColour.swift ios/scripts/spine-colour-check.swift -o /tmp/spine-colour-check
//   /tmp/spine-colour-check out.png cover1.jpg cover2.jpg ...
//
// For each cover it prints the average colour (what spines used before), the main colour
// (`SpineColour.dominant`), that colour toned for the shelf and the lettering colour, and draws
// them in one picture: the cover, a spine in the average colour, and the spine as the widget
// draws it, with a bar in the lettering colour.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
enum SpineColourCheck {
    static func pixels(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? bytes : nil
    }

    static func colour(_ c: SpineColour.RGB) -> CGColor {
        CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
    }

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count >= 2 else {
            print("usage: spine-colour-check out.png cover.jpg ...")
            exit(2)
        }
        let out = URL(fileURLWithPath: args[0])
        var rows: [(image: CGImage, average: SpineColour.RGB, spine: SpineColour.RGB, ink: SpineColour.RGB)] = []
        for path in args.dropFirst() {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let one = pixels(image, width: 1, height: 1),
                  let many = pixels(image, width: 24, height: 36),
                  let mainHex = SpineColour.dominant(rgba: many), let main = SpineColour.RGB(hex: mainHex) else {
                print("\(path): not an image")
                continue
            }
            let average = SpineColour.RGB(Double(one[0]) / 255, Double(one[1]) / 255, Double(one[2]) / 255)
            let spine = SpineColour.shelf(main)
            let ink = SpineColour.lettering(on: spine)
            rows.append((image, average, spine, ink))
            print("\((path as NSString).lastPathComponent): average \(average.hex)  main \(mainHex)  on the shelf \(spine.hex)  lettering \(ink.hex)")
        }
        guard !rows.isEmpty else { exit(1) }

        // One column per cover: the cover, the old spine (average), the new spine.
        let column = 80, coverHeight = 108, spineHeight = 150, gap = 14, margin = 24
        let width = margin * 2 + rows.count * column
        let height = margin * 2 + coverHeight + gap + spineHeight + gap + spineHeight
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
        context.setFillColor(CGColor(srgbRed: 0.09, green: 0.07, blue: 0.06, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (i, row) in rows.enumerated() {
            let x = margin + i * column
            // CoreGraphics counts from the bottom: new spine at the bottom, old above it, cover on top.
            let newY = margin, oldY = margin + spineHeight + gap, coverY = oldY + spineHeight + gap
            context.draw(row.image, in: CGRect(x: x + 4, y: coverY, width: 72, height: coverHeight))
            context.setFillColor(colour(row.average))
            context.fill(CGRect(x: x + 22, y: oldY, width: 36, height: spineHeight))
            context.setFillColor(CGColor(srgbRed: 244 / 255, green: 239 / 255, blue: 228 / 255, alpha: 0.9))
            context.fill(CGRect(x: x + 36, y: oldY + 30, width: 8, height: spineHeight - 50))
            context.setFillColor(colour(row.spine))
            context.fill(CGRect(x: x + 22, y: newY, width: 36, height: spineHeight))
            context.setFillColor(colour(row.ink))
            context.fill(CGRect(x: x + 36, y: newY + 30, width: 8, height: spineHeight - 50))
        }
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        print("wrote \(out.path)")
    }
}
