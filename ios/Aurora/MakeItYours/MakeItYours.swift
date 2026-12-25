import Observation
import SwiftUI

/// "Make it yours", the walkthrough of the ways to customize Book Worms. It opens by itself once
/// (MakeItYoursOnce), and from Settings, Search and What's new. The website has the same steps in the same order at /make-it-yours
/// (src/domain/make-it-yours.ts), without the app icon and widgets, which a website doesn't have.
enum MakeItYoursStep: String, CaseIterable, Identifiable {
    case genres, books, theme, picture, bookcase, icon, widgets, more

    var id: String { rawValue }

    var title: String {
        switch self {
        case .genres: "What do you like to read?"
        case .books: "Pick your favorite books"
        case .theme: "Pick a theme"
        case .picture: "Choose your picture"
        case .bookcase: "Set up your bookcase"
        case .icon: "Pick an app icon"
        case .widgets: "Add a widget"
        case .more: "More to make yours"
        }
    }

    var detail: String {
        switch self {
        case .genres: "Your favorites show on your page, and Discover looks for more like them."
        case .books: "Up to eight, for your page's Top 8. They don't go in your Library, so add what you've read there whenever you like."
        case .theme: "It colors the whole app, and friends see it on your page."
        case .picture: "Friends and clubs see it beside your name."
        case .bookcase: "Your Library stands on these shelves, and friends see them on your page."
        case .icon: "It changes on your Home Screen right away."
        case .widgets: "Your book, your shelf and your goals, without opening the app."
        case .more: "Open any of these now. This walkthrough stays in Settings, under Appearance."
        }
    }

    /// The steps this account and device have.
    static func steps(genres: Bool, shelfLook: Bool, icons: Bool) -> [MakeItYoursStep] {
        allCases.filter { step in
            switch step {
            case .genres: genres
            case .bookcase: shelfLook
            case .icon: icons
            default: true
            }
        }
    }
}

enum MakeItYours {
    /// Above the first step when it opened by itself (MAKE_IT_YOURS_INTRO on the website).
    static let intro = "A few quick ways to make Book Worms yours. Close this any time. It stays in Settings, under Appearance."
    /// The same line at the largest text sizes, where the whole of it would push the first step off the screen.
    static let introShort = "A few quick ways to make Book Worms yours. Close this any time."
}

/// Your picks: shown at once across the app, and saved a moment later, one save at a time.
@MainActor
@Observable
final class MakeItYoursModel {
    typealias Load = @MainActor () async throws -> MyPageSettings
    typealias Send = @MainActor (MyPageSettings, AppLook?) async throws -> Void

    private(set) var settings = MyPageSettings()
    private(set) var loaded = false
    /// Why the last load or save didn't work.
    private(set) var error: String?
    /// Something was saved since this opened.
    private(set) var hasSaved = false

    private var saved = MyPageSettings()
    private let load: Load
    private let send: Send
    /// How long a pick waits for the next one: a color well sends every shade you drag across.
    private let pause: Duration
    private var waiting: Task<Void, Never>?
    private var running: Task<Bool, Never>?

    init(pause: Duration = .milliseconds(500), load: @escaping Load, send: @escaping Send) {
        self.pause = pause
        self.load = load
        self.send = send
    }

    convenience init(api: AuroraAPI) {
        self.init(load: { try await api.myPageSettings() }, send: { try await api.saveMyPage($0, look: $1) })
    }

    var isUnsaved: Bool { loaded && settings != saved }

    func start() async {
        guard !loaded else { return }
        error = nil
        do {
            let fresh = try await load()
            settings = fresh
            saved = fresh
            loaded = true
            show()
        } catch {
            self.error = "Couldn't load your choices. Check your connection and try again."
        }
    }

    func change(_ edit: (inout MyPageSettings) -> Void) {
        guard loaded else { return }
        var next = settings
        edit(&next)
        guard next != settings else { return }
        settings = next
        show()
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: self.pause)
            if !Task.isCancelled { await self.save() }
        }
    }

    /// Saves what isn't saved yet, now. False when it couldn't be: `error` says so, and the picks
    /// stay, to go along with the next save.
    @discardableResult
    func save() async -> Bool {
        waiting?.cancel()
        waiting = nil
        // A save under way also takes what was picked while it ran.
        if let running { return await running.value }
        guard isUnsaved else { return true }
        // A task of its own, so nothing that ends the wait can cut a save short.
        let task = Task { await self.sendAll() }
        running = task
        return await task.value
    }

    private func sendAll() async -> Bool {
        defer { running = nil }
        while settings != saved {
            let sending = settings
            do {
                try await send(sending, sending.look == saved.look ? nil : sending.look)
            } catch {
                self.error = "Couldn't save that. Check your connection and try again."
                return false
            }
            saved = sending
            hasSaved = true
            error = nil
        }
        return true
    }

    /// Customize your page, opened from the last step, saved this: the next pick starts from it.
    func adopt(_ changed: MyPageSettings) {
        settings = changed
        saved = changed
        hasSaved = true
    }

    /// Closing without what couldn't be saved: the app goes back to what the account has.
    func revert() {
        waiting?.cancel()
        waiting = nil
        guard isUnsaved else { return }
        settings = saved
        error = nil
        show()
    }

    /// The whole app wears it right away.
    private func show() {
        AppThemeStore.shared.update(theme: settings.theme, appWide: settings.appWide, books: ProfileSpaceRules.backdropBooks(settings))
        if let look = settings.look { AppearancePrefs.store(look) }
        if settings.shelfLookReady { UserDefaults.standard.set(settings.shelfLook.stored, forKey: ShelfLook.storageKey) }
    }
}
