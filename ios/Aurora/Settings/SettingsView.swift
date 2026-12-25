import AuthenticationServices
import PhotosUI
import SwiftUI

/// Lets any view reach the API without threading it through.
private struct AuroraAPIKey: EnvironmentKey {
    static let defaultValue: AuroraAPI? = nil
}

extension Notification.Name {
    /// Posted when Settings saves your profile, photo or preferences, so open profile
    /// pages and the account button update without closing Settings.
    static let auroraProfileChanged = Notification.Name("auroraProfileChanged")
}

extension EnvironmentValues {
    var auroraAPI: AuroraAPI? {
        get { self[AuroraAPIKey.self] }
        set { self[AuroraAPIKey.self] = newValue }
    }
}

/// Account settings, matching the website's Settings page: profile, appearance, reading,
/// privacy and account. Everything saves as you change it; a new username waits for Save.
struct SettingsView: View {
    let api: AuroraAPI
    /// Opens scrolled to Privacy, like the website's /settings#privacy (the profile's
    /// "Change who can see it" link).
    var startsAtPrivacy = false
    @Environment(AuthModel.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @Environment(DeepLinks.self) private var links
    @Environment(ShelfModel.self) private var shelf

    /// Keeps reader marks with the account (AnnotationSync). On unless switched off on this device.
    @AppStorage(AnnotationSync.enabledKey) private var syncMarks = true
    /// Home's "Listening to …?" card, on this device. "Don't show again" on the card turns it off.
    @AppStorage(ListeningNudge.enabledKey) private var listeningNudge = true
    @State private var profile: EditableProfile?
    @State private var savedProfile: EditableProfile?
    @State private var settings = AccountSettings.defaults
    /// The weekly friend league is opt in; nil until it has loaded.
    @State private var leagueJoined: Bool?
    /// "Let anyone open my page"; nil until it's read, and then its switch is left out.
    @State private var publicPage: Bool?
    @State private var loadError: String?
    @State private var profileError: String?
    @State private var settingsStatus: String?
    @State private var isSavingProfile = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isUploadingPhoto = false
    @State private var exportURL: URL?
    @State private var isExporting = false
    @State private var goodreadsURL: URL?
    @State private var isExportingGoodreads = false
    @State private var showsDelete = false
    @State private var showsPassword = false
    @State private var customizingTheme = false
    @State private var makingItYours = false
    @State private var importingBooks = false
    @State private var confirmSignOut = false
    /// Open reports, when this account runs Book Worms; nil for everyone else.
    @State private var operatorReports: Int?
    @State private var saveTask: Task<Void, Never>?
    @State private var usageStatsFailed = false
    @State private var weeklyPicksFailed = false
    @State private var messagesFromFailed = false
    @State private var profanityFilterFailed = false
    @State private var genreSaveTask: Task<Void, Never>?
    @State private var profileSaveTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
          ScrollViewReader { proxy in
            Form {
                Group {
                    if let loadError {
                        Section { Text(loadError).foregroundStyle(Theme.danger) }
                    }
                    if profile != nil { profileSection }
                    appearanceSection
                    FinishMomentSection(api: api)
                    readingSection
                    NotificationSettingsSection(api: api)
                    privacySection.id(Self.privacyAnchor)
                    accountSection
                    helpSection
                    aboutSection
                }
                .themedRows()
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationTitle("Settings")
            .usageScreen("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                // Other fields save themselves; Save is for a new username or a failed save.
                if profile?.username != savedProfile?.username || (profileError != nil && profile != savedProfile) {
                    ToolbarItem(placement: .confirmationAction) {
                        ConfirmButton(isSavingProfile ? "Saving…" : "Save") { saveProfile() }
                            .disabled(isSavingProfile)
                    }
                }
            }
            .task {
                await load()
                // After loading: the profile section appears then and would push Privacy down.
                if startsAtPrivacy {
                    try? await Task.sleep(for: .milliseconds(150))
                    Motion.run { proxy.scrollTo(Self.privacyAnchor, anchor: .top) }
                }
            }
            // A "What's new" button was tapped: close Settings so the app can go there.
            .onChange(of: links.pending) { _, route in if route != nil { dismiss() } }
            .onChange(of: photoItem) { _, item in if let item { upload(item) } }
            .onChange(of: profile) { _, _ in scheduleProfileSave() }
            .sheet(isPresented: $showsPassword) { SetPasswordView() }
            .sheet(isPresented: $customizingTheme) {
                CustomizePageSheet(api: api, onSaved: { saved in
                    // Keep this sheet's copy in step, or its next save would put the old look back.
                    if let look = saved.look { settings.look = look }
                }, startStep: .theme)
            }
            .sheet(isPresented: $makingItYours) {
                MakeItYoursView(api: api) { saved in
                    if let look = saved.look { settings.look = look }
                }
            }
            .sheet(isPresented: $importingBooks) {
                ImportBooksView(api: api) { await shelf.refresh() }
            }
            .sheet(isPresented: $showsDelete) {
                DeleteAccountSheet(api: api, username: savedProfile?.username ?? "")
            }
          }
        }
        // Done keeps unsaved profile edits instead of dropping them.
        .sheetClose("Done", disabled: isSavingProfile) {
            if profile != nil, profile != savedProfile { saveProfile(thenDismiss: true) } else { dismiss() }
        }
        .followsAppTheme()
        // "See it again" plays the finish moment over this sheet.
        .showsFinishMoment(inSheet: true)
    }

    private static let privacyAnchor = "privacy"

    // MARK: Sections

    private var profileSection: some View {
        Section {
            HStack(spacing: 16) {
                AvatarImage(url: profile?.avatarUrl, name: profile?.displayName ?? "", outlined: true)
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 8) {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Text(isUploadingPhoto ? "Uploading…" : profile?.avatarUrl == nil ? "Add a photo" : "Change photo")
                            .accentWords()
                    }
                    .disabled(isUploadingPhoto)
                    if profile?.avatarUrl != nil {
                        DestructiveButton("Remove photo") { removePhoto() }
                            .disabled(isUploadingPhoto)
                    }
                }
                .buttonStyle(.borderless)
            }
            TextField("Name", text: binding(\.displayName))
                .textContentType(.name)
            HStack(spacing: 2) {
                Text("@").foregroundStyle(Theme.inkFaint)
                TextField("username", text: binding(\.username))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            TextField("Bio: what do you like to read?", text: Binding(
                get: { profile?.bio ?? "" },
                set: { profile?.bio = String($0.prefix(500)) }
            ), axis: .vertical)
                .lineLimit(2 ... 6)
            NavigationLink {
                GenrePicker(genres: genresBinding)
            } label: {
                LabeledContent("Favorite genres") {
                    Text(profile?.favoriteGenres.isEmpty == false ? profile!.favoriteGenres.joined(separator: ", ") : "None")
                        .lineLimit(1)
                }
            }
            if let profileError { Text(profileError).foregroundStyle(Theme.danger) }
        } header: {
            Text("Profile")
        } footer: {
            Text("Your name, username, photo and bio are visible to people signed in to Book Worms. If you let anyone open your page, people without an account see your name, username and photo too.")
        }
    }

    private var appearanceSection: some View {
        Section {
            // Night or Paper, the cover glow and your colors are all picked on your page
            // (Customize your page > Theme). This opens that step alone and comes back here.
            opensSheet({ customizingTheme = true }) {
                LabeledContent("Theme and colors") {
                    Text(settings.look.name(with: AppThemeStore.shared.theme)).foregroundStyle(Theme.inkMuted)
                }
            }
            opensSheet({ makingItYours = true }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Make it yours")
                    Text("A few quick picks: a theme, a bookcase, and where to find the rest.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
            Picker("Icon size", selection: setting(\.iconSize)) {
                ForEach(IconSize.allCases) { Text($0.label).tag($0.rawValue) }
            }
            // The Home Screen icon: this phone only, so it isn't part of the account.
            if UIApplication.shared.supportsAlternateIcons { AppIconPickerRow() }
            NavigationLink("Widgets") { WidgetsPage() }
        } header: {
            Text("Appearance")
        } footer: {
            Text("Night or Paper, your colors and the glow are all in Theme and colors, and the website matches. Large icons make the toolbar buttons bigger, and the tab rail on an iPhone Duo. The app icon is for this device only.")
        }
    }

    /// A row that opens a sheet, with the arrow of the rows that open a page.
    private func opensSheet<Words: View>(_ open: @escaping () -> Void, @ViewBuilder label: () -> Words) -> some View {
        let label = label()
        return Button(action: open) {
            HStack(spacing: 8) {
                // A long value goes under the title; the arrow still belongs at the edge.
                label.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Theme.ink)
    }

    private var readingSection: some View {
        Section {
            Picker("I usually read", selection: Binding(
                get: { settings.defaultFormat ?? "any" },
                set: { settings.defaultFormat = $0 == "any" ? nil : $0; scheduleSave() }
            )) {
                Text("A mix").tag("any")
                Text("Paper").tag("physical")
                Text("Ebook").tag("ebook")
                Text("Audiobook").tag("audiobook")
            }
            Picker("Log progress in", selection: setting(\.progressUnit)) {
                Text("Pages").tag("page")
                Text("Percent").tag("percent")
            }
            Toggle("Spoiler shield on new books", isOn: setting(\.defaultSpoilerShield))
            if profile != nil {
                Toggle("Filter strong language", isOn: Binding(
                    get: { profile?.filterProfanity ?? true },
                    set: { setProfanityFilter($0) }
                ))
            }
            Toggle("Sync highlights and bookmarks", isOn: $syncMarks)
                .onChange(of: syncMarks) { _, on in
                    // Back on: catch up at once with what changed while it was off.
                    if on { Task { await AnnotationSync.shared.sync() } }
                }
            Toggle("Ask what I'm listening to", isOn: $listeningNudge)
            NavigationLink("Log Audible from a screenshot") { AudibleAutoLogView() }
            Button("Import from Goodreads and more") { importingBooks = true }
                .foregroundStyle(Theme.ink)
        } header: {
            Text("Reading")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("New books in your library start with this format and spoiler shield. The shield hides club discussion past where you are.")
                Text(Self.syncMarksHint)
                Text(Self.listeningNudgeHint)
                if profanityFilterFailed { Text("Couldn't save Filter strong language. Try again.").foregroundStyle(Theme.danger) }
            }
        }
    }

    private var privacySection: some View {
        Section {
            // Long questions with long answers: the answer goes under the question, at the row's
            // edge (the system's row dropped it to an indented second line).
            StackedPicker(title: "Who can see my reading", selection: setting(\.shelfVisibility), options: [
                ("everyone", "Anyone on Book Worms"),
                ("friends_and_clubs", "Friends and clubmates"),
                ("friends", "Friends only"),
                ("only_me", "Only me"),
            ])
            if publicPage != nil {
                PublicPageToggle(api: api, isOn: Binding(get: { publicPage ?? false }, set: { publicPage = $0 }), shelfVisibility: settings.shelfVisibility)
            }
            StackedPicker(title: "Friend requests and club invites from", selection: setting(\.friendRequestsFrom), options: [
                ("everyone", "Anyone"),
                ("clubmates", "People in my clubs"),
                ("nobody", "Nobody"),
            ])
            StackedPicker(title: "Who can message me", selection: Binding(get: { settings.messagesFrom }, set: { setMessagesFrom($0) }), options: [
                ("friends", "Friends"),
                ("nobody", "No one"),
            ])
            Toggle("Show when I'm reading", isOn: setting(\.showReadingNow))
            if let leagueJoined {
                Toggle("Join the weekly friend league", isOn: Binding(get: { leagueJoined }, set: { setLeagueJoined($0) }))
            }
            Toggle("Picked for you each week", isOn: Binding(get: { settings.weeklyPicks }, set: { setWeeklyPicks($0) }))
        } header: {
            Text("Privacy")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(privacyHint)
                Text(Self.messagesFromHint)
                if messagesFromFailed { Text("Couldn't save who can message you. Try again.").foregroundStyle(Theme.danger) }
                Text("People who can see your reading get a green ring on your photo while you read in the app or just after you log, and see when you were last active.")
                Text("In the league, friends who have joined see your pages, days read and finishes for the week, and you see theirs. If your reading is set to Only me, they won't see you.")
                Text(Self.weeklyPicksHint)
                if weeklyPicksFailed { Text("Couldn't save Picked for you. Try again.").foregroundStyle(Theme.danger) }
                if let settingsStatus { Text(settingsStatus).foregroundStyle(Theme.danger) }
            }
        }
    }

    /// What "Sync highlights and bookmarks" does, under the Reading settings.
    static let syncMarksHint =
        "Highlights, notes, bookmarks and saved words from the reader are kept with your account, so they're on your other devices and on each book's page. Only you see them. Switch it off and new ones stay on this \(DeviceName.model)."

    /// What "Ask what I'm listening to" does, under the Reading settings.
    static let listeningNudgeHint =
        "If something is playing when you open Book Worms, Home asks if it's your audiobook and offers to update your place. This switch is for this \(DeviceName.model) only."

    /// The same words as the website's switch (`WEEKLY_PICKS_HINT` in src/domain/settings.ts).
    static let weeklyPicksHint =
        "Claude, an AI model made by Anthropic, picks books for Discover from your library (titles, authors, ratings and moods) and what you told Discover. Never your name or email. Switch it off and nothing is sent, and your current list is removed."

    /// The same words as under the website's choice (`MESSAGES_FROM_HINT` in src/domain/settings.ts).
    static let messagesFromHint =
        "Only friends can ever message you. No one also stops you from writing to them. Your clubs' chats aren't affected."

    private var privacyHint: String {
        switch settings.shelfVisibility {
        case "everyone": "Anyone signed in can see your library, progress, goal and reviews."
        case "friends": "Only friends see your library. Clubmates won't see your progress."
        case "only_me": "Your library and progress stay private, even from your clubs."
        default: "Friends and people in your clubs can see your library, progress, goal and reviews."
        }
    }

    private var accountSection: some View {
        Group {
            // Sign-in: who you are and how you get back in, with the note about it right below.
            Section {
                if case .signedIn(_, let email) = auth.state, let email {
                    // Stacked rather than side by side: a long address squeezed beside its
                    // label wrapped and hyphenated mid-word.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Signed in as")
                        Text(email)
                            .foregroundStyle(Theme.inkMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
                AccentButton(auth.hasPassword ? "Change password" : "Set a password") { showsPassword = true }
            } header: {
                Text("Account")
            } footer: {
                Text(auth.hasPassword ? "Sign in with your password or a code sent to your email." : "You sign in with a code sent to your email. Add a password to sign in without waiting for it.")
            }
            Section {
                NavigationLink("What's new") { WhatsNewListView(inSettings: true, makeItYours: { makingItYours = true }).environment(\.auroraAPI, api) }
                if let exportURL {
                    ShareLink("Share my data", item: exportURL).accentWords()
                } else {
                    AccentButton(isExporting ? "Preparing…" : "Download my data") { export() }
                        .disabled(isExporting)
                }
                if let goodreadsURL {
                    ShareLink("Share library for Goodreads", item: goodreadsURL).accentWords()
                } else {
                    AccentButton(isExportingGoodreads ? "Preparing…" : "Library for Goodreads (CSV)") { exportGoodreads() }
                        .disabled(isExportingGoodreads)
                }
            }
            Section {
                // Asks first: since the You tab's gear opens Settings (Connor 2026-12-16), this
                // is the one way to sign out, and the old account menu asked too.
                AccentButton("Sign out") { confirmSignOut = true }
                    .confirmationDialog("Sign out of Book Worms?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                        Button("Sign out", role: .destructive) { Task { await auth.signOut() } }
                    }
                DestructiveButton("Delete account…") { showsDelete = true }
            }
        }
    }

    /// Send feedback, and anonymous usage stats and crash reports on or off (same as the website's
    /// Settings → Help improve Book Worms).
    private var helpSection: some View {
        Section {
            NavigationLink("Send feedback") { FeedbackView(api: api) }
            // No switch until stats are really collected (UsageStats.appID set): an "on"
            // switch that sends nothing misleads people, and the App Store privacy label
            // declares no usage data yet. Same rule on the website.
            if UsageStats.isConfigured {
                Toggle("Share anonymous usage stats and crash reports", isOn: Binding(
                    get: { settings.shareUsageStats },
                    set: { setUsageStats($0) }
                ))
            }
        } header: {
            Text("Help improve Book Worms")
        } footer: {
            if UsageStats.isConfigured {
                if usageStatsFailed {
                    Text("Couldn't save that. Try again.").foregroundStyle(Theme.danger)
                } else {
                    Text("Counts like \u{201C}someone opened Library\u{201D} help us see what's hard to use, and crash reports help us fix what breaks. Never your name, books, clubs or anything you type. This switch covers the website and the \(DeviceName.model) app.")
                }
            }
        }
    }

    /// Help, the rules, where the book data comes from, and (for the people who run Book
    /// Worms) the reports inbox on the website.
    /// The Support page's "How Book Worms is paid for" section (store referral commissions).
    private static var paidForURL: URL? {
        var components = URLComponents(url: AppConfig.webURL.appending(path: "support"), resolvingAgainstBaseURL: false)
        components?.fragment = "paid-for"
        return components?.url
    }

    private var aboutSection: some View {
        Section {
            UpdateAvailableRow()
            if let operatorReports {
                Link(destination: AppConfig.webURL.appending(path: "reports")) {
                    LabeledContent("Reports inbox", value: operatorReports == 0 ? "All clear" : "\(operatorReports) waiting")
                }
            }
            if let mail = URL(string: "mailto:\(AppConfig.supportEmail)") {
                Link(destination: mail) { LabeledContent("Contact support", value: AppConfig.supportEmail) }
            }
            Link("Book Worms on the web", destination: AppConfig.webURL)
            Link("Help and support", destination: AppConfig.webURL.appending(path: "support"))
                .task { operatorReports = await api.operatorOpenReports() }
            if let paidFor = Self.paidForURL {
                Link("How it's paid for", destination: paidFor)
            }
            Link("Terms of Use", destination: AppConfig.webURL.appending(path: "terms"))
            Link("Privacy Policy", destination: AppConfig.webURL.appending(path: "privacy"))
            NavigationLink("Book data credits") {
                List {
                    Group {
                        Section {
                            ForEach(AppConfig.dataCredits, id: \.name) { credit in
                                Link(credit.name, destination: credit.url)
                            }
                        } footer: {
                            Text("Book Worms doesn't have its own catalog. Book details, covers, comic issues and audiobook chapter times come from these services. Covers and descriptions belong to their publishers and authors. Lists of the issues a collected edition reprints come from the Grand Comics Database under CC BY-SA 4.0.")
                        }
                    }
                    .themedRows()
                }
                .scrollContentBackground(.hidden)
                .background(AmbientBackground())
                .navigationTitle("Book data")
            }
            NavigationLink("Acknowledgements") { AcknowledgementsView() }
        } header: {
            Text("About")
        } footer: {
            if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                Text("Book Worms \(version)")
            }
        }
        .tint(Theme.ink)
    }

    // MARK: Bindings

    private func binding<T>(_ keyPath: WritableKeyPath<EditableProfile, T>) -> Binding<T> where T: SettingsPlaceholder {
        Binding(
            get: { profile?[keyPath: keyPath] ?? T.placeholder },
            set: { profile?[keyPath: keyPath] = $0 }
        )
    }

    /// Genres are picked on their own screen with no Save button there, so they save as you
    /// tap them (like the language filter) instead of waiting for the profile's Save.
    private var genresBinding: Binding<[String]> {
        Binding(
            get: { profile?.favoriteGenres ?? [] },
            set: { genres in
                let previous = savedProfile?.favoriteGenres ?? []
                profile?.favoriteGenres = genres
                savedProfile?.favoriteGenres = genres
                genreSaveTask?.cancel()
                genreSaveTask = Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled else { return }
                    do {
                        try await api.setFavoriteGenres(genres)
                        profileError = nil
                        Self.announceChange()
                    } catch {
                        // Leave the change unsaved so the Save button offers another try.
                        if savedProfile?.favoriteGenres == genres { savedProfile?.favoriteGenres = previous }
                        profileError = "Couldn't save your genres. Tap Save to try again."
                    }
                }
            }
        )
    }

    /// A settings field that saves itself (and updates the local appearance cache).
    private func setting<T>(_ keyPath: WritableKeyPath<AccountSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: {
                settings[keyPath: keyPath] = $0
                AppearancePrefs.store(settings)
                scheduleSave()
            }
        )
    }

    /// The usage-stats switch saves on its own (see `AccountSettings.shareUsageStats`) and is
    /// obeyed on this device at once.
    private func setUsageStats(_ on: Bool) {
        settings.shareUsageStats = on
        usageStatsFailed = false
        UsageStats.switchMoved = true
        UsageStats.storeOptOut(!on)
        Task {
            do {
                try await api.setShareUsageStats(on)
            } catch {
                settings.shareUsageStats = !on
                UsageStats.storeOptOut(on)
                usageStatsFailed = true
            }
        }
    }

    /// "Who can message me" saves on its own (see `AccountSettings.messagesFrom`).
    private func setMessagesFrom(_ who: String) {
        let was = settings.messagesFrom
        guard who != was else { return }
        settings.messagesFrom = who
        messagesFromFailed = false
        Task {
            do {
                try await api.setMessagesFrom(who)
            } catch {
                settings.messagesFrom = was
                messagesFromFailed = true
            }
        }
    }

    /// The "Picked for you" switch saves on its own (see `AccountSettings.weeklyPicks`).
    private func setWeeklyPicks(_ on: Bool) {
        settings.weeklyPicks = on
        weeklyPicksFailed = false
        Task {
            do {
                try await api.setWeeklyPicks(on)
                AppearancePrefs.store(settings)
                Self.announceChange()
            } catch {
                settings.weeklyPicks = !on
                weeklyPicksFailed = true
            }
        }
    }

    /// "Filter strong language" saves on its own. If the save fails the switch goes back, so
    /// it never shows a choice the server doesn't have.
    private func setProfanityFilter(_ on: Bool) {
        // Both copies, so the switch alone never counts as an unsaved profile edit.
        profile?.filterProfanity = on
        savedProfile?.filterProfanity = on
        profanityFilterFailed = false
        Task {
            do {
                try await api.setProfanityFilter(on)
            } catch {
                profile?.filterProfanity = !on
                savedProfile?.filterProfanity = !on
                profanityFilterFailed = true
            }
        }
    }

    // MARK: Actions

    private func load() async {
        do {
            async let p = api.editableProfile()
            async let s = api.accountSettings()
            let (loadedProfile, loadedSettings) = try await (p, s)
            profile = loadedProfile
            savedProfile = loadedProfile
            if let loadedSettings {
                settings = loadedSettings
                AppearancePrefs.store(loadedSettings)
            } else {
                // Never saved: start from what this phone shows today.
                settings.look = AppearancePrefs.deviceLook
                settings.iconSize = UserDefaults.standard.string(forKey: IconSize.storageKey) ?? IconSize.standard.rawValue
            }
            async let choice = try? api.publicPageChoice()
            leagueJoined = try? await api.leagueJoined()
            publicPage = await choice?.isOn
        } catch {
            loadError = "Couldn't load your settings. Close this and try again."
        }
    }

    private func setLeagueJoined(_ joined: Bool) {
        leagueJoined = joined
        Task {
            do {
                try await api.setLeagueJoined(joined)
                settingsStatus = nil
            } catch {
                leagueJoined = !joined
                settingsStatus = "Couldn't save your settings. Check your connection."
            }
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = settings
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            do {
                try await api.saveAccountSettings(snapshot)
                settingsStatus = nil
                Self.announceChange()
            } catch {
                settingsStatus = "Couldn't save your settings. Check your connection."
            }
        }
    }

    static func announceChange() {
        NotificationCenter.default.post(name: .auroraProfileChanged, object: nil)
    }

    /// Name, bio and genres save a moment after you stop typing, like the preferences below,
    /// so your profile behind this sheet updates straight away. A new username waits for
    /// Save or Done: half-typed usernames shouldn't go live.
    private func scheduleProfileSave() {
        profileSaveTask?.cancel()
        guard let profile, let savedProfile, profile != savedProfile,
              profile.username == savedProfile.username,
              !profile.displayName.trimmingCharacters(in: .whitespaces).isEmpty
        else { return }
        profileSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, !isSavingProfile, let current = self.profile else { return }
            do {
                try await api.saveProfile(current)
                // Only mark what was sent as saved; later keystrokes start another save.
                self.savedProfile = current
                profileError = nil
                Self.announceChange()
            } catch {
                profileError = "Couldn't save your profile. Tap Save to try again."
            }
        }
    }

    private func saveProfile(thenDismiss: Bool = false) {
        guard let profile else { return }
        let username = profile.username.trimmingCharacters(in: .whitespaces).lowercased()
        guard username.range(of: "^[a-z0-9_]{3,24}$", options: .regularExpression) != nil else {
            profileError = "Usernames are 3–24 lowercase letters, numbers or underscores."
            return
        }
        guard !profile.displayName.trimmingCharacters(in: .whitespaces).isEmpty else {
            profileError = "Add a name."
            return
        }
        isSavingProfile = true
        Task {
            do {
                try await api.saveProfile(profile)
                self.profile?.username = username
                savedProfile = self.profile
                profileError = nil
                Self.announceChange()
                if thenDismiss { dismiss() }
            } catch {
                profileError = ErrorText.reason(error)
            }
            isSavingProfile = false
        }
    }

    private func upload(_ item: PhotosPickerItem) {
        isUploadingPhoto = true
        Task {
            defer { isUploadingPhoto = false; photoItem = nil }
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let jpeg = AvatarImage.squareJPEG(from: data)
                else { throw URLError(.cannotDecodeContentData) }
                let url = try await api.setAvatar(jpeg: jpeg)
                profile?.avatarUrl = url
                savedProfile?.avatarUrl = url
                profileError = nil
                Self.announceChange()
            } catch {
                profileError = "Couldn't upload that photo."
            }
        }
    }

    private func removePhoto() {
        isUploadingPhoto = true
        Task {
            defer { isUploadingPhoto = false }
            do {
                _ = try await api.setAvatar(jpeg: nil)
                profile?.avatarUrl = nil
                savedProfile?.avatarUrl = nil
                Self.announceChange()
            } catch {
                profileError = "Couldn't remove your photo."
            }
        }
    }

    private func export() {
        isExporting = true
        Task {
            defer { isExporting = false }
            exportURL = try? await api.exportData()
            if exportURL == nil { settingsStatus = "Couldn't prepare your data. Try again." }
        }
    }

    private func exportGoodreads() {
        isExportingGoodreads = true
        Task {
            defer { isExportingGoodreads = false }
            goodreadsURL = try? await api.exportGoodreads()
            if goodreadsURL == nil { settingsStatus = "Couldn't prepare your library. Try again." }
        }
    }
}

/// Lets `binding(_:)` return something while the profile is still loading.
protocol SettingsPlaceholder { static var placeholder: Self { get } }
extension String: SettingsPlaceholder { static var placeholder: String { "" } }
extension Array: SettingsPlaceholder { static var placeholder: [Element] { [] } }

// MARK: - Pieces

struct AvatarImage: View {
    let url: String?
    let name: String
    /// A ring in the accent color, like the one round your photo in the tab bar: for the place
    /// you change your picture, where the edge has to be easy to see.
    var outlined = false

    var body: some View {
        ZStack {
            Circle().fill(Theme.accentSoft)
            // The initial scales with the circle, so a 24 pt leaderboard face and an 80 pt
            // profile photo show the same serif letter in proportion.
            GeometryReader { geo in
                Text(name.first.map { String($0).uppercased() } ?? "?")
                    .font(Theme.displayFixed(min(geo.size.width, geo.size.height) * 0.55))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let url, let parsed = URL(string: url) {
                AsyncImage(url: parsed) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
        }
        .clipShape(Circle())
        .overlay {
            if outlined {
                Circle().strokeBorder(Theme.accent, lineWidth: 2)
            } else {
                Circle().stroke(Theme.line, lineWidth: 1)
            }
        }
    }

    /// Square-crops and shrinks a photo to 512px JPEG before upload.
    static func squareJPEG(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let side = min(image.size.width, image.size.height)
        let target = min(512, side)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: {
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            return f
        }())
        let scaled = renderer.image { _ in
            let scale = target / side
            let w = image.size.width * scale
            let h = image.size.height * scale
            image.draw(in: CGRect(x: (target - w) / 2, y: (target - h) / 2, width: w, height: h))
        }
        return scaled.jpegData(compressionQuality: 0.86)
    }
}

struct GenrePicker: View {
    @Binding var genres: [String]
    @State private var draft = ""

    static let suggested = [
        "Fantasy", "Science fiction", "Mystery", "Thriller", "Romance", "Literary fiction",
        "Historical fiction", "Horror", "Nonfiction", "Memoir", "Graphic novels", "Poetry",
    ]

    private func has(_ g: String) -> Bool { genres.contains { $0.caseInsensitiveCompare(g) == .orderedSame } }

    private func toggle(_ g: String) {
        if has(g) {
            genres.removeAll { $0.caseInsensitiveCompare(g) == .orderedSame }
        } else if genres.count < 12 {
            genres.append(g)
        }
    }

    var body: some View {
        let custom = genres.filter { g in !Self.suggested.contains { $0.caseInsensitiveCompare(g) == .orderedSame } }
        Form {
            Group {
                Section {
                    ForEach(Self.suggested + custom, id: \.self) { g in
                        Button {
                            toggle(g)
                        } label: {
                            HStack {
                                Text(g).foregroundStyle(Theme.ink)
                                Spacer()
                                if has(g) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                    }
                } footer: {
                    Text("Pick up to 12. They show on your profile.")
                }
                Section("Add your own") {
                    HStack {
                        TextField("Cozy fantasy, manga…", text: $draft)
                            .onSubmit(addDraft)
                        AccentButton("Add", action: addDraft)
                            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || genres.count >= 12)
                    }
                }
            }
            .themedRows()
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("Favorite genres")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addDraft() {
        let g = String(draft.trimmingCharacters(in: .whitespaces).prefix(32))
        guard !g.isEmpty, !has(g), genres.count < 12 else { draft = ""; return }
        genres.append(g.prefix(1).uppercased() + g.dropFirst())
        draft = ""
    }
}

struct DeleteAccountSheet: View {
    let api: AuroraAPI
    let username: String
    @Environment(AuthModel.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var isDeleting = false
    @State private var error: FormError?

    private var confirmed: Bool {
        !username.isEmpty && typed.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "@", with: "") == username
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Your profile, library, progress, reviews, goals and settings are erased. This can't be undone.", systemImage: "trash")
                    Label("Clubs you own pass to the longest-standing admin or member. Clubs with nobody else are deleted.", systemImage: "person.2")
                    Label("Your discussion comments stay in their clubs, shown as from a deleted account.", systemImage: "text.bubble")
                    Label("Books on this \(DeviceName.model) stay on this \(DeviceName.model).", systemImage: DeviceName.symbol)
                    Label("If you signed in with Apple, Apple asks you to confirm, and Book Worms is removed from your Apple Account.", systemImage: "apple.logo")
                }
                .font(.callout)
                .foregroundStyle(Theme.inkMuted)
                Section {
                    TextField(username, text: $typed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Type \(username) to confirm")
                }
                FormErrorSection(error)
                Section {
                    DestructiveButton(isDeleting ? "Deleting…" : "Delete my account") { delete() }
                        .disabled(!confirmed || isDeleting)
                }
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle("Delete account")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        .sheetClose("Cancel")
    }

    private func delete() {
        isDeleting = true
        error = nil
        Task {
            // Sign in with Apple accounts confirm with Apple once more, so we can revoke
            // Book Worms' access to the Apple ID as Apple asks.
            if await api.usesSignInWithApple() {
                do {
                    let code = try await AppleReauthorizer().authorizationCode()
                    await api.revokeSignInWithApple(authorizationCode: code)
                } catch let failure as ASAuthorizationError where failure.code == .canceled {
                    isDeleting = false
                    return
                } catch {
                    // Apple couldn't be reached; still delete. The reader can remove the app
                    // under Settings → Apple Account → Sign in with Apple.
                }
            }
            do {
                try await api.deleteAccount()
                await auth.signOut()
            } catch {
                self.error = FormError("Couldn't delete your account. Check your connection and try again.")
                isDeleting = false
            }
        }
    }
}
