#if DEBUG
import SwiftUI
import UIKit

/// Debug-only: opens a comic file in the real reader and steps through it by itself, so
/// Panel View can be watched on a simulator without anyone tapping. Launch with
///
///     -layoutHarness comic -comicFile <path> [-comicPage <first page, from 1>]
///         [-comicSteps 60] [-comicInterval 1.2] [-comicPanelView 0] [-comicCrop 1]
///
/// Each step is a tap on the right side of the screen. After every step it writes a
/// screenshot just after the tap (`step-NNN-a.png`, mid-animation) and once things have
/// settled (`step-NNN.png`), plus a line of state to `steps.log`, all in the app's
/// Documents/comic-harness folder. Lines starting "WARN" are things that look wrong:
/// a page with panels that isn't showing one, a panel cut off by the screen edge, and so on.
///
/// `-layoutHarness showcase-comic` opens a comic it draws itself and stays on the page, for
/// pictures of the reader (`-readerChrome 1` shows its controls).
enum ComicHarness {
    static var isActive: Bool { LayoutHarness.mode == "comic" }

    static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static let step = Notification.Name("ComicHarness.step")
    /// Asks the pager to log its state; the object is the step number.
    static let report = Notification.Name("ComicHarness.report")

    static let outputDirectory: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("comic-harness", isDirectory: true)
    }()

    private static let started = Date()

    static func resetOutput() {
        try? FileManager.default.removeItem(at: outputDirectory)
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    }

    /// Prints the line (prefixed "[comic]") and adds it to steps.log with the time since launch.
    static func log(_ line: String) {
        guard isActive else { return }
        let stamped = String(format: "%7.2f ", Date().timeIntervalSince(started)) + line
        print("[comic] " + stamped)
        let url = outputDirectory.appendingPathComponent("steps.log")
        let data = Data((stamped + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    @MainActor
    static func snapshot(_ name: String) {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        try? image.pngData()?.write(to: outputDirectory.appendingPathComponent("\(name).png"))
    }
}

struct ComicHarnessView: View {
    @State private var library = LibraryStore()
    @State private var sessions = SessionLog()
    @State private var book: LocalBook?
    @State private var failure: String?
    /// Stays on a comic drawn here, for pictures.
    var stays = false

    var body: some View {
        Group {
            if let book {
                ComicReaderView(book: book, library: library, sessions: sessions, api: nil)
            } else if let failure {
                Text(failure).foregroundStyle(.white).padding()
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .task { await start() }
    }

    private func start() async {
        ComicHarness.resetOutput()
        Showcase.applyAppTheme()
        var prefs = ComicPreferences.load()
        prefs.panelView = !stays && ComicHarness.argument("-comicPanelView") != "0"
        prefs.cropBorders = ComicHarness.argument("-comicCrop") == "1"
        prefs.spreadMode = .single
        prefs.save()

        guard let path = stays ? ComicSample.file()?.path : ComicHarness.argument("-comicFile") else {
            failure = "Pass -comicFile <path>."
            ComicHarness.log("FAIL no -comicFile")
            return
        }
        do {
            let result = try await BookImporter.importComic(from: URL(fileURLWithPath: path), into: library)
            let imported: LocalBook
            switch result {
            case .added(let added): imported = added
            case .alreadyInLibrary(let existing): imported = existing
            }
            let first = max(0, (Int(ComicHarness.argument("-comicPage") ?? (stays ? "3" : "1")) ?? 1) - 1)
            library.update(imported.id) {
                $0.comic?.page = first
                $0.comic?.vertical = false
            }
            ComicHarness.log("opened \(imported.title) pages=\(imported.comic?.pageCount ?? 0) start=\(first + 1) panelView=\(prefs.panelView) crop=\(prefs.cropBorders)")
            book = library.book(id: imported.id)
            await drive()
        } catch {
            failure = error.localizedDescription
            ComicHarness.log("FAIL import: \(error.localizedDescription)")
        }
    }

    private func drive() async {
        // `-showcaseScript comic-settings` and the like: a sheet, instead of stepping through.
        if let name = ShowcaseDriver.scriptName {
            ShowcaseDriver.enableAccessibility()
            await ShowcaseDriver.run(ShowcaseDriver.steps(named: name))
            return
        }
        if stays { return }
        let steps = Int(ComicHarness.argument("-comicSteps") ?? "") ?? 60
        let interval = max(0.5, Double(ComicHarness.argument("-comicInterval") ?? "") ?? 1.2)
        try? await Task.sleep(for: .seconds(3))
        NotificationCenter.default.post(name: ComicHarness.report, object: 0)
        ComicHarness.snapshot("step-000")
        for step in 1...max(1, steps) {
            ComicHarness.log("tap \(step)")
            NotificationCenter.default.post(name: ComicHarness.step, object: nil)
            try? await Task.sleep(for: .seconds(0.15))
            ComicHarness.snapshot(String(format: "step-%03d-a", step))
            try? await Task.sleep(for: .seconds(interval - 0.15))
            NotificationCenter.default.post(name: ComicHarness.report, object: step)
            ComicHarness.snapshot(String(format: "step-%03d", step))
        }
        ComicHarness.log("done")
    }
}

/// Eight pages of drawn panels, as a PDF: enough of a comic to see the reader around it.
private enum ComicSample {
    static func file() -> URL? {
        let page = CGRect(x: 0, y: 0, width: 660, height: 1020)
        let colors: [UIColor] = [.systemIndigo, .systemOrange, .systemTeal, .systemPink, .systemYellow, .systemGreen]
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for number in 1 ... 8 {
                context.beginPage()
                UIColor.white.setFill()
                context.fill(page)
                let panels = [
                    CGRect(x: 30, y: 30, width: 600, height: 300), CGRect(x: 30, y: 350, width: 290, height: 320),
                    CGRect(x: 340, y: 350, width: 290, height: 320), CGRect(x: 30, y: 690, width: 600, height: 300),
                ]
                for (i, panel) in panels.enumerated() {
                    colors[(number + i) % colors.count].setFill()
                    context.fill(panel)
                    UIColor.black.setStroke()
                    UIBezierPath(rect: panel).stroke()
                    "\(number).\(i + 1)".draw(at: CGPoint(x: panel.minX + 20, y: panel.minY + 16), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 44), .foregroundColor: UIColor.black])
                }
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("The Harbor Light 003.pdf")
        do { try data.write(to: url) } catch { return nil }
        return url
    }
}
#endif
