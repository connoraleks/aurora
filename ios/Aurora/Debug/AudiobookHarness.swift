#if DEBUG
import AVFoundation
import SwiftUI
import UIKit

/// Debug-only: imports an audio file and shows the audiobook player with it, so its screens
/// can be looked at on a simulator without signing in or tapping. Launch with
///
///     -layoutHarness audiobook -audioFile <a file, or a folder of files>
///         [-audioScreen player|bar|chapters] [-audioAt <seconds into the book>]
///         [-audioSpeed 1.5] [-audioSleep <minutes>] [-audioPlay 1]
///         [-showcaseAppTheme custom] [-showcaseCards <cards>]
///
///   player:   the player's own screen (the default)
///   bar:      a tab-like page with the bar that sits above the tabs
///   chapters: the player with its chapter list open
///
/// Nothing is sent anywhere: the client points at an .invalid host. A line of state goes to
/// the console ("[audiobook] ...") once it has settled, and again five seconds later when
/// `-audioPlay 1` asked it to play, so a run can check the clock moved.
enum AudiobookHarness {
    static var isActive: Bool { LayoutHarness.mode == "audiobook" }

    static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// `-audioFile <path>`, or an hour of quiet made here for `-audioFile silence`, for a Mac with
    /// no audiobook at hand.
    static func file() throws -> URL? {
        guard let path = argument("-audioFile") else { return nil }
        guard path == "silence" else { return URL(fileURLWithPath: path) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("silence.m4a")
        try? FileManager.default.removeItem(at: url)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let minute = AVAudioFrameCount(16000 * 60)
        guard let quiet = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: minute) else { return nil }
        quiet.frameLength = minute
        for _ in 0 ..< 65 { try file.write(from: quiet) }
        return url
    }

    static var screen: String { argument("-audioScreen") ?? "player" }

    static func log(_ line: String) { print("[audiobook] " + line) }
}

struct AudiobookHarnessView: View {
    @State private var library = LibraryStore()
    @State private var sessions = SessionLog()
    @State private var book: LocalBook?
    @State private var failure: String?
    @State private var showsChapters = false

    private var player: AudiobookPlayer { AudiobookPlayer.shared }

    var body: some View {
        Group {
            if let book {
                if AudiobookHarness.screen == "bar" {
                    barPage
                } else {
                    AudiobookPlayerView(book: book, api: nil)
                        .sheet(isPresented: $showsChapters) { AudiobookChaptersSheet(isPresented: $showsChapters) }
                }
            } else if let failure {
                Text(failure).foregroundStyle(.white).padding()
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .environment(library)
        .environment(sessions)
        .task { await start() }
    }

    /// Stands in for a tab: rows to scroll, a tab bar under them, and the bar between.
    private var barPage: some View {
        TabView {
            NavigationStack {
                List(1 ..< 30, id: \.self) { row in
                    Text("Row \(row)")
                }
                .themedForm()
                .navigationTitle("Library")
            }
            .miniPlayer(api: LayoutHarness.api)
            .tabItem { Label("Library", systemImage: "books.vertical") }

            Color.clear
                .tabItem { Label("Home", systemImage: "house") }
        }
    }

    private func start() async {
        Showcase.applyAppTheme()
        guard let path = AudiobookHarness.argument("-audioFile") else {
            failure = "Pass -audioFile <path>."
            AudiobookHarness.log("FAIL no -audioFile")
            return
        }
        player.connect(library: library, sessions: sessions, api: LayoutHarness.api)
        do {
            let result = try await BookImporter.importBook(from: URL(fileURLWithPath: path), into: library)
            let imported: LocalBook
            switch result {
            case .added(let added): imported = added
            case .alreadyInLibrary(let existing): imported = existing
            }
            guard imported.isAudio else {
                failure = "That file isn't an audiobook."
                AudiobookHarness.log("FAIL not audio: \(path)")
                return
            }
            player.open(imported, play: false)
            if let speed = AudiobookHarness.argument("-audioSpeed").flatMap(Double.init) { player.setSpeed(speed) }
            if let at = AudiobookHarness.argument("-audioAt").flatMap(Double.init) { player.seek(to: at) }
            if let minutes = AudiobookHarness.argument("-audioSleep").flatMap(Int.init) { player.setSleepTimer(.minutes(minutes)) }
            book = library.book(id: imported.id)
            let plays = AudiobookHarness.argument("-audioPlay") == "1"
            if plays { player.play() }

            try? await Task.sleep(for: .seconds(1.5))
            if AudiobookHarness.screen == "chapters" { showsChapters = true }
            report("ready")
            if plays {
                try? await Task.sleep(for: .seconds(5))
                report("after 5s")
            }
        } catch {
            failure = error.localizedDescription
            AudiobookHarness.log("FAIL import: \(error.localizedDescription)")
        }
    }

    private func report(_ label: String) {
        let audio = library.book(id: player.bookId ?? UUID())?.audio
        AudiobookHarness.log(
            "\(label): title=\(player.title) files=\(audio?.tracks.count ?? 0) chapters=\(player.chapters.count) "
                + "duration=\(Int(player.duration)) position=\(String(format: "%.1f", player.position)) "
                + "chapter=\(player.chapterTitle ?? "-") percent=\(String(format: "%.2f", player.percent)) "
                + "playing=\(player.isPlaying) speed=\(player.speed) saved=\(String(format: "%.1f", audio?.position ?? -1)) "
                + "failure=\(player.failure ?? "-")"
        )
    }
}
#endif
