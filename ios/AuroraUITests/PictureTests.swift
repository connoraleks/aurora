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
            let parts = item.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            let script = parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil
            let more = parts.count > 2 ? parts[2].split(separator: " ").map(String.init) : []
            for theme in list("THEMES", "night") {
                for text in list("TEXT", "normal") {
                    let name = "\(item.replacingOccurrences(of: "[^A-Za-z0-9.-]+", with: "+", options: .regularExpression))-\(theme)-\(text)\(unfolded ? "-unfolded" : "")"
                    XCTContext.runActivity(named: name) { _ in
                        app.open(parts[0], arguments(theme: theme, text: text, script: script) + more)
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
        XCTAssertEqual(app.frame.width > 560, unfolded, "the simulator didn't fold or unfold: the app is \(app.frame.size)")
        var last: Data?
        for page in 1 ... (Int(setting("PAGES") ?? "") ?? 1) {
            if page > 1 { app.swipeUp(velocity: .slow) }
            let picture = settled()
            // The same picture again is the end of the page.
            if picture.pngRepresentation == last { return }
            last = picture.pngRepresentation
            keepPicture("\(name)-\(page)", picture)
        }
    }

    private var unfolded: Bool { setting("FOLD") == "unfolded" }

    /// The app once two looks in a row are the same, or after eight seconds for one that keeps moving.
    /// Not the main screen's picture: the Duo has two, and which one is lit depends on the fold.
    private func settled() -> XCUIScreenshot {
        var picture = app.screenshot()
        for _ in 0 ..< 8 {
            Thread.sleep(forTimeInterval: 1)
            let next = app.screenshot()
            if next.pngRepresentation == picture.pngRepresentation { return next }
            picture = next
        }
        return picture
    }

    private func setting(_ name: String) -> String? {
        ProcessInfo.processInfo.environment["PICTURES_\(name)"].flatMap { $0.isEmpty ? nil : $0 }
    }

    private func list(_ name: String, _ usual: String, separator: Character = ",") -> [String] {
        (setting(name) ?? usual).split(separator: separator).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
