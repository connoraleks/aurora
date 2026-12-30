import UIKit
import XCTest

/// Takes pictures of chosen screens on the sample library, for looking at rather than testing.
/// `ios/scripts/check.sh pictures` runs it and says what can be chosen; the "iPhone pictures"
/// workflow does that on GitHub.
final class PictureTests: XCTestCase {
    private let app = XCUIApplication()

    func testTakePictures() throws {
        // A screen that doesn't open still gets its picture, and the rest theirs.
        continueAfterFailure = true
        let every = SampleScreens.all.map(\.screen).joined(separator: ",")
        for item in list("SCREENS", every) {
            // "you:you-theme" plays a script on the screen first (ShowcaseDriver), to open a sheet.
            // "reader::-readerChrome 0" adds arguments for that one picture, after a second colon.
            // "library:hold=Lantern_Keeper" holds the book with those words, for its menu, and
            // "library:hold=Hollow_Pines>Lend_this_copy" then taps that in it.
            // "library:tap=Shelf>Cozy_winter>Add_books" taps each in turn, rows of a menu too.
            // "chat-friend:type=Message" taps the box with that hint, for the keyboard, and
            // "home:type=Title>map:-showcaseSheet search" then types what follows.
            // An underscore is a space inside one: "reader:reader-search:-readerSearch harbor_master".
            let parts = item.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            let hold = parts.count > 1 && parts[1].hasPrefix("hold=") ? parts[1].dropFirst("hold=".count).replacingOccurrences(of: "_", with: " ").split(separator: ">").map(String.init) : []
            let taps = parts.count > 1 && parts[1].hasPrefix("tap=") ? parts[1].dropFirst("tap=".count).replacingOccurrences(of: "_", with: " ").split(separator: ">").map(String.init) : []
            let box = parts.count > 1 && parts[1].hasPrefix("type=") ? parts[1].dropFirst("type=".count).replacingOccurrences(of: "_", with: " ").split(separator: ">").map(String.init) : []
            let script = parts.count > 1 && !parts[1].isEmpty && hold.isEmpty && taps.isEmpty && box.isEmpty ? parts[1] : nil
            let more = parts.count > 2 ? parts[2].split(separator: " ").map { $0.replacingOccurrences(of: "_", with: " ") } : []
            for theme in list("THEMES", "night") {
                for text in list("TEXT", "normal") {
                    let name = "\(item.replacingOccurrences(of: "[^A-Za-z0-9.-]+", with: "+", options: .regularExpression))-\(theme)-\(text)\(fold == "folded" ? "" : "-\(fold)")"
                    XCTContext.runActivity(named: name) { _ in
                        app.open(parts[0], arguments(theme: theme, text: text, script: script) + more)
                        if let held = hold.first {
                            let thing = app.button(held)
                            XCTAssertTrue(thing.waitForExistence(timeout: 40), "nothing to hold says “\(held)”")
                            thing.press(forDuration: 1.2)
                            for words in hold.dropFirst() {
                                let row = app.button(words)
                                XCTAssertTrue(row.waitForExistence(timeout: 10), "the menu has no “\(words)”")
                                row.tap()
                            }
                        }
                        for words in taps {
                            let thing = app.button(words)
                            XCTAssertTrue(thing.waitForExistence(timeout: 40), "nothing to tap says “\(words)”")
                            thing.tap()
                        }
                        if let hint = box.first {
                            let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", hint)).firstMatch
                            // A form makes the rows further down only once they're scrolled to.
                            if !field.waitForExistence(timeout: 20) {
                                for _ in 1...4 where !field.exists { app.swipeUp(velocity: .slow) }
                            }
                            XCTAssertTrue(field.waitForExistence(timeout: 20), "no box says “\(hint)”")
                            field.tap()
                            if let words = box.dropFirst().first { field.typeText(words) }
                        }
                        take(name, screen: parts[0], scripted: parts.count > 1)
                    }
                }
            }
        }
    }

    private func arguments(theme: String, text: String, script: String?) -> [String] {
        // Night and Paper are the app's two looks; any other name is one of the app themes.
        var arguments = ["night", "paper"].contains(theme) ? ["-showcaseTheme", theme] : ["-showcaseAppTheme", theme]
        if text == "largest" { arguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        if let script { arguments += ["-showcaseScript", script] }
        return arguments + list("OPTIONS", "", separator: " ")
    }

    private func take(_ name: String, screen: String, scripted: Bool) {
        if scripted {
            // Its steps wait a few seconds between taps, more on a slow Mac.
            Thread.sleep(forTimeInterval: 15)
        } else if let says = SampleScreens.all.first(where: { $0.screen == screen })?.says {
            XCTAssertTrue(app.text(says).waitForExistence(timeout: 40), "\(screen) doesn't show “\(says)”")
        }
        // The Duo is 466 points wide folded, and at least 600 either way up unfolded.
        XCTAssertEqual(app.frame.width > 560, fold != "folded", "the simulator didn't fold or unfold: the app is \(app.frame.size)")
        var last: Data?
        for page in 1 ... (Int(setting("PAGES") ?? "") ?? 1) {
            if page > 1 { app.swipeUp(velocity: .slow) }
            guard let picture = settled() else { return XCTFail("no picture of \(name): is check.sh running this?") }
            // The same picture again is the end of the page.
            if picture == last { return }
            last = picture
            check(picture, name)
            XCTAssertNoThrow(try picture.write(to: folder.appending(path: "pictures/\(name)-\(page).png")))
        }
    }

    private var fold: String { setting("FOLD") ?? "folded" }

    /// Where check.sh writes, on the Mac: a simulator's tests can write there too.
    private var folder: URL { URL(filePath: setting("OUT") ?? NSTemporaryDirectory()) }

    /// The screen once two looks in a row are the same, or after eight seconds for one that keeps moving.
    private func settled() -> Data? {
        var picture = look()
        for _ in 0 ..< 8 {
            Thread.sleep(forTimeInterval: 1)
            // The Mac now and then fails to take one: ask again.
            guard let next = look() else { continue }
            if next == picture { return next }
            picture = next
        }
        return picture
    }

    /// Has check.sh take the picture, because the test's own one of the unfolded Duo is black: it
    /// answers a file called "ask" with "look.png".
    /// The simulator misses one now and then (about one in several hundred), so it asks again.
    private func look() -> Data? {
        for _ in 0 ..< 3 { if let picture = lookOnce() { return picture } }
        return nil
    }

    private func lookOnce() -> Data? {
        let ask = folder.appending(path: "camera/ask"), look = folder.appending(path: "camera/look.png")
        try? FileManager.default.removeItem(at: look)
        guard FileManager.default.createFile(atPath: ask.path, contents: nil) else { return nil }
        for _ in 0 ..< 300 where FileManager.default.fileExists(atPath: ask.path) { Thread.sleep(forTimeInterval: 0.1) }
        return try? Data(contentsOf: look)
    }

    private func check(_ picture: Data, _ name: String) {
        guard let image = UIImage(data: picture)?.cgImage else { return XCTFail("the picture of \(name) can't be read") }
        // The unfolded Duo is wide until it's turned.
        XCTAssertEqual(image.width > image.height, fold == "unfolded", "the picture of \(name) is \(image.width) by \(image.height)")
        XCTAssertFalse(isBlack(image), "the picture of \(name) is black: it's of the screen that's off")
    }

    private func isBlack(_ image: CGImage) -> Bool {
        // Drawn into a single gray pixel, that pixel is the picture's average.
        guard let pixel = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        pixel.interpolationQuality = .medium
        pixel.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel.data?.load(as: UInt8.self) == 0
    }

    private func setting(_ name: String) -> String? {
        ProcessInfo.processInfo.environment["PICTURES_\(name)"].flatMap { $0.isEmpty ? nil : $0 }
    }

    private func list(_ name: String, _ usual: String, separator: Character = ",") -> [String] {
        (setting(name) ?? usual).split(separator: separator).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
