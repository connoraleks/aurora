import SwiftUI

/// Make it yours opens by itself once for each account: right after signing up, or for an older
/// account the next time the app opens. Opening it any way counts, so closing it is enough. The
/// account remembers (signup_answers.make_it_yours_seen_at, which the website reads and writes
/// too), and this phone keeps a note so it needn't ask.
@MainActor
struct MakeItYoursOnce {
    /// What this start of the app may open by itself. One thing at a time: What's new waits until
    /// the walkthrough has been had, and then for the next start.
    enum Start { case walkthrough, whatsNew, nothing }

    /// This phone's note: opened, and whether the account has been told.
    private enum Note: String { case here, account }

    /// Accounts that had it open in this run of the app.
    private static var openedNow: Set<String> = []

    /// Longer than this and somebody is already busy with something: next time, then.
    static let patience: TimeInterval = 6

    let account: String
    var defaults = UserDefaults.standard
    /// Whether the account has had it.
    var ask: () async throws -> Bool
    /// Tells the account it has.
    var tell: () async throws -> Void

    init(account: String, defaults: UserDefaults = .standard, ask: @escaping () async throws -> Bool, tell: @escaping () async throws -> Void) {
        self.account = account
        self.defaults = defaults
        self.ask = ask
        self.tell = tell
    }

    /// For whoever is signed in.
    init?(api: AuroraAPI) {
        guard let account = api.placeOwner else { return nil }
        self.init(account: account, ask: { try await api.hasSeenMakeItYours() }, tell: { try await api.saveMakeItYoursSeen() })
    }

    static func noteKey(_ account: String) -> String { "makeItYours.seen.\(account)" }

    private var note: Note? {
        get { defaults.string(forKey: Self.noteKey(account)).flatMap(Note.init(rawValue:)) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: Self.noteKey(account)) }
    }

    /// It's on screen: that's it for this account.
    func opened() async {
        Self.openedNow.insert(account)
        guard note != .account else { return }
        note = .here
        await tellAccount()
    }

    /// `busy`: something else has the screen, or a link asked for a place of its own.
    func start(busy: () -> Bool) async -> Start {
        if note == nil {
            let asked = Date.now
            // Offline, or the account can't say: never on a guess.
            guard let seen = try? await ask() else { return .nothing }
            // Opened from Settings meanwhile.
            guard note == nil else { return .nothing }
            guard seen else {
                return Date.now.timeIntervalSince(asked) > Self.patience || busy() ? .nothing : .walkthrough
            }
            note = .account
        }
        // Opened while offline: the account hears about it now.
        if note == .here { await tellAccount() }
        return Self.openedNow.contains(account) ? .nothing : .whatsNew
    }

    private func tellAccount() async {
        do {
            try await tell()
            note = .account
        } catch {
            // Told at the next start instead.
        }
    }
}

extension MakeItYoursOnce {
    /// Whether this start of the app belongs to something else: a link, a notification, a shortcut
    /// or a file opened it or was followed, or a sheet, the reader or a question is up.
    static func isBusy(links: DeepLinks, places: PlaceLinks = .shared) -> Bool {
        places.hasLed || links.pending != nil || PushRegistration.shared.openedPath != nil
            || QuickActions.shared.pending != nil || !IncomingFiles.shared.waiting.isEmpty || somethingIsUp
    }

    private static var somethingIsUp: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .contains { $0.rootViewController?.presentedViewController != nil }
    }
}

/// How the walkthrough came to be open.
enum MakeItYoursOpening: Identifiable {
    /// From Settings, Search or What's new.
    case asked
    /// By itself, once (MakeItYoursOnce): its first step says why it's here.
    case byItself

    var id: Self { self }
}
