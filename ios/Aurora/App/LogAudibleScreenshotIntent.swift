import AppIntents
import UIKit
import UniformTypeIdentifiers
import UserNotifications

/// "Log Audible Screenshot", a Shortcuts action: reads a screenshot of the Audible player on the
/// phone and saves your place in the audiobook you're listening to, without opening the app.
/// Readers run it from a Shortcuts automation when Audible opens or when they take a screenshot,
/// or from Back Tap / the Action button (Settings → Log Audible automatically shows how).
/// Pictures that aren't a player are skipped silently, so a screenshot automation can run it on
/// every screenshot. The result shows as a notification that opens the book.
struct LogAudibleScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Audible Screenshot"
    static let description = IntentDescription(
        // App Store Connect refuses a build whose App Intent text names an Apple device
        // (ITMS-90626, "cannot contain 'iphone'"). src/domain/app-intent-copy.test.ts checks this.
        "Reads a screenshot of the Audible player and saves your place in the audiobook you're listening to. Pictures that aren't Audible's player are skipped.",
        categoryName: "Progress"
    )
    static let openAppWhenRun = false

    @Parameter(
        title: "Screenshot",
        description: "A screenshot of the Audible player, like the one Take Screenshot makes.",
        // The iOS 16 form: the `supportedContentTypes:` one needs iOS 18, and the app supports 17.
        supportedTypeIdentifiers: ["public.image"],
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var screenshot: IntentFile?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$screenshot) in Book Worms")
    }

    /// Returns nothing on purpose: when the last action of a shortcut run from Back Tap or the
    /// Action button gives back a value, iOS leaves a result card with a share button on screen
    /// (Connor, 2026-12-18). The notification says what happened instead, and Settings → Log
    /// Audible automatically shows the last outcome.
    @MainActor
    func perform() async throws -> some IntentResult {
        guard let screenshot else {
            // The most common setup mistake: Take Screenshot isn't linked to this action.
            _ = await AudibleScreenshotLogger.noScreenshot()
            return .result()
        }
        _ = await AudibleScreenshotLogger.log(imageData: screenshot.data)
        return .result()
    }
}

/// Makes the action easy to find in Shortcuts (Book Worms' own section), and by Siri phrase.
struct AuroraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogAudibleScreenshotIntent(),
            phrases: ["Log my Audible screenshot in \(.applicationName)"],
            shortTitle: "Log Audible Screenshot",
            systemImageName: "headphones"
        )
    }
}

/// The work behind the action, kept apart so the app can call it too.
@MainActor
enum AudibleScreenshotLogger {
    /// Reads the picture, picks the book, saves the place and posts a notification. Returns the
    /// notification's text, or nil when the picture wasn't a player (nothing is posted then).
    static func log(imageData: Data) async -> String? {
        let (message, outcome) = await read(imageData: imageData)
        AudibleLogStatus.record(outcome)
        return message
    }

    /// No picture came in: says how to link Take Screenshot, and leads to the setup screen.
    static func noScreenshot() async -> String {
        AudibleLogStatus.record(.noScreenshot)
        let fix = "No screenshot reached Book Worms. In your shortcut, Take Screenshot goes right before Log Audible Screenshot, and the word Screenshot in it should be blue."
        _ = await notify(title: "Your Audible shortcut needs a fix", body: fix + " Tap to see how.", bookId: nil, href: "/audible")
        return fix
    }

    private static func read(imageData: Data) async -> (String?, AudibleLogStatus.Outcome) {
        let (message, saved) = await place(imageData: imageData)
        guard let message else { return (nil, .notPlayer) }
        return (message, saved ? .saved : .notSaved)
    }

    /// The message (nil when the picture isn't a player) and whether the place is saved.
    private static func place(imageData: Data) async -> (String?, Bool) {
        guard let services = AppServices.shared else { return (nil, false) }
        let api = services.api
        guard let image = UIImage(data: imageData)?.cgImage else { return (nil, false) }
        let text = await ScreenText.recognize(in: image)
        // Not a player at all: stop before touching the network.
        guard AudibleLog.isPlayer(PlayerScreenshot.read(text)) else { return (nil, false) }

        let entries: [ShelfEntry]
        do {
            entries = try await api.shelf().filter { $0.status == "reading" }
        } catch {
            return (await notify(title: "Couldn't save your place", body: "Book Worms couldn't reach your library. Check you're online and signed in.", bookId: nil), false)
        }
        guard !entries.isEmpty else {
            return (await notify(title: "Nothing to log it to", body: "Mark the audiobook as reading in Book Worms first.", bookId: nil), false)
        }
        var books: [AudibleLog.Book] = []
        for entry in entries {
            let lists = (try? await api.chapterLists(bookId: entry.bookId))?.lists ?? Chapters.Lists()
            books.append(AudibleLog.Book(
                id: entry.id, percent: entry.progressPercent, totalSeconds: entry.totalSeconds,
                isAudiobook: entry.format == "audiobook",
                chapters: Chapters.merge(lists), audioSeconds: lists.audioSeconds
            ))
        }

        switch AudibleLog.decide(text: text, books: books) {
        case .notPlayer:
            return (nil, false)
        case .cantPlace(let chapter):
            let found = chapter.map { "Found \"\($0)\", but " } ?? "Found Audible's player, but "
            return (await notify(title: "Couldn't place that screenshot",
                                body: found + "not where it is in your book. Add the audiobook's length when you log it in Book Worms once.",
                                bookId: nil), false)
        case .unsure:
            return (await notify(title: "Which book was that?",
                                body: "That screenshot fits more than one book you're reading. Log it from the book in Book Worms.",
                                bookId: nil), false)
        case .alreadyThere:
            // Opening Audible again without listening: nothing new, and no notification to wave away.
            return ("Already up to date.", true)
        case .wentBack(let id, let place):
            let entry = entries.first { $0.id == id }
            return (await notify(title: entry?.book.title ?? "Not saved",
                                body: "That's earlier than your last log (\(AudibleLog.summary(place))). Open the book to move back.",
                                bookId: entry?.bookId), false)
        case .log(let id, let place):
            guard let entry = entries.first(where: { $0.id == id }) else { return (nil, false) }
            do {
                try await api.logManualProgress(
                    entry: entry, format: "audiobook", percent: place.percent,
                    positionSeconds: place.positionSeconds, totalSeconds: place.totalSeconds, chapter: place.chapter,
                    mode: place.byChapter ? .chapter : .left, via: .shortcut, shownSpeed: place.speed
                )
            } catch {
                return (await notify(title: "Couldn't save your place", body: ErrorText.reason(error), bookId: entry.bookId), false)
            }
            return (await notify(title: entry.book.title, body: "Saved your place: \(AudibleLog.summary(place))", bookId: entry.bookId), true)
        }
    }

    /// A local notification (when the reader allowed notifications); tapping it opens the book.
    private static func notify(title: String, body: String, bookId: UUID?, href: String? = nil) async -> String {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.threadIdentifier = "audible-log"
            if let path = href ?? bookId.map({ "/books/\($0.uuidString.lowercased())" }) { content.userInfo = ["href": path] }
            // One at a time: a newer log replaces the last banner instead of stacking up.
            let request = UNNotificationRequest(identifier: "audible-log", content: content, trigger: nil)
            try? await center.add(request)
        }
        return "\(title): \(body)"
    }
}
