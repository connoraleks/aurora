import Foundation
import Supabase

/// The reader's editable profile (`profiles`, own row).
struct EditableProfile: Codable, Equatable {
    var username: String
    var displayName: String
    var bio: String?
    var avatarUrl: String?
    var favoriteGenres: [String]
    var filterProfanity: Bool

    enum CodingKeys: String, CodingKey {
        case username
        case displayName = "display_name"
        case bio
        case avatarUrl = "avatar_url"
        case favoriteGenres = "favorite_genres"
        case filterProfanity = "filter_profanity"
    }
}

/// Account settings (`user_settings`). Mirrors src/domain/settings.ts; a reader who never
/// saved any gets `.defaults`.
struct AccountSettings: Codable, Equatable {
    var theme: String = "night"
    var backdropStyle: String = "cover"
    var backdropIntensity: Int = 100
    /// "standard" or "large" (IconSize): icons in the app's own chrome, on every device.
    var iconSize: String = IconSize.standard.rawValue
    var defaultFormat: String?
    var progressUnit: String = "page"
    var defaultSpoilerShield: Bool = true
    var shelfVisibility: String = "friends_and_clubs"
    var friendRequestsFrom: String = "everyone"
    /// Friends see a green ring on your picture while you read or just after you log, and when you were last active.
    var showReadingNow: Bool = true
    /// Anonymous usage stats on or off, for the website and the app alike. Read with the rest
    /// but saved on its own (`setShareUsageStats`), so saving another setting from a phone
    /// that hasn't heard of a change made elsewhere can never switch stats back on.
    var shareUsageStats: Bool = true
    /// The weekly "Picked for you" list in Discover. Making it sends the reader's shelf to
    /// Anthropic; off means nothing is sent and no list is kept (the database enforces both).
    /// Saved on its own like the stats switch (`setWeeklyPicks`), so a phone that hasn't
    /// heard it was switched off elsewhere can never switch it back on.
    var weeklyPicks: Bool = true
    /// Private messages: "friends" or "nobody" (a club's chat is for its members either way).
    /// Saved on its own (`setMessagesFrom`) for the same reason.
    var messagesFrom: String = "friends"

    static let defaults = AccountSettings()

    /// Night or Paper and the cover glow, which Customize your page saves with your theme.
    var look: AppLook {
        get { AppLook(theme: theme, backdropStyle: backdropStyle, backdropIntensity: backdropIntensity) }
        set {
            theme = newValue.theme
            backdropStyle = newValue.backdropStyle
            backdropIntensity = newValue.backdropIntensity
        }
    }

    enum CodingKeys: String, CodingKey {
        case theme
        case backdropStyle = "backdrop_style"
        case backdropIntensity = "backdrop_intensity"
        case iconSize = "icon_size"
        case defaultFormat = "default_format"
        case progressUnit = "progress_unit"
        case defaultSpoilerShield = "default_spoiler_shield"
        case shelfVisibility = "shelf_visibility"
        case friendRequestsFrom = "friend_requests_from"
        case showReadingNow = "show_reading_now"
        case shareUsageStats = "share_usage_stats"
        case weeklyPicks = "weekly_picks"
        case messagesFrom = "messages_from"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "night"
        backdropStyle = try c.decodeIfPresent(String.self, forKey: .backdropStyle) ?? "cover"
        backdropIntensity = try c.decodeIfPresent(Int.self, forKey: .backdropIntensity) ?? 100
        iconSize = try c.decodeIfPresent(String.self, forKey: .iconSize) ?? IconSize.standard.rawValue
        defaultFormat = try c.decodeIfPresent(String.self, forKey: .defaultFormat)
        progressUnit = try c.decodeIfPresent(String.self, forKey: .progressUnit) ?? "page"
        defaultSpoilerShield = try c.decodeIfPresent(Bool.self, forKey: .defaultSpoilerShield) ?? true
        shelfVisibility = try c.decodeIfPresent(String.self, forKey: .shelfVisibility) ?? "friends_and_clubs"
        friendRequestsFrom = try c.decodeIfPresent(String.self, forKey: .friendRequestsFrom) ?? "everyone"
        showReadingNow = try c.decodeIfPresent(Bool.self, forKey: .showReadingNow) ?? true
        shareUsageStats = try c.decodeIfPresent(Bool.self, forKey: .shareUsageStats) ?? true
        weeklyPicks = try c.decodeIfPresent(Bool.self, forKey: .weeklyPicks) ?? true
        messagesFrom = try c.decodeIfPresent(String.self, forKey: .messagesFrom) ?? "friends"
    }

    // Encode default_format even when nil, so "A mix" clears it. share_usage_stats,
    // weekly_picks and messages_from are left out on purpose (see `shareUsageStats`,
    // `weeklyPicks` and `messagesFrom`).
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(theme, forKey: .theme)
        try c.encode(backdropStyle, forKey: .backdropStyle)
        try c.encode(backdropIntensity, forKey: .backdropIntensity)
        try c.encode(iconSize, forKey: .iconSize)
        try c.encode(defaultFormat, forKey: .defaultFormat)
        try c.encode(progressUnit, forKey: .progressUnit)
        try c.encode(defaultSpoilerShield, forKey: .defaultSpoilerShield)
        try c.encode(shelfVisibility, forKey: .shelfVisibility)
        try c.encode(friendRequestsFrom, forKey: .friendRequestsFrom)
        try c.encode(showReadingNow, forKey: .showReadingNow)
    }
}

extension AuroraAPI {
    private static let profileColumns = "username, display_name, bio, avatar_url, favorite_genres, filter_profanity"

    func editableProfile() async throws -> EditableProfile {
        let userId = try await currentUserId()
        return try await client
            .from("profiles")
            .select(Self.profileColumns)
            .eq("id", value: userId.uuidString)
            .single()
            .execute()
            .value
    }

    /// Saves name, username, bio, genres and the language filter. Throws `usernameTaken`.
    func saveProfile(_ profile: EditableProfile) async throws {
        let userId = try await currentUserId()
        struct Update: Encodable {
            let username: String
            let display_name: String
            let bio: String?
            let favorite_genres: [String]
            let filter_profanity: Bool
        }
        let bio = profile.bio?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await client
                .from("profiles")
                .update(Update(
                    username: profile.username.trimmingCharacters(in: .whitespaces).lowercased(),
                    display_name: profile.displayName.trimmingCharacters(in: .whitespaces),
                    bio: bio?.isEmpty == false ? bio : nil,
                    favorite_genres: profile.favoriteGenres,
                    filter_profanity: profile.filterProfanity
                ))
                .eq("id", value: userId.uuidString)
                .execute()
            UsageStats.onboardingFinished()
        } catch let error as PostgrestError where error.code == "23505" {
            throw AccountError.usernameTaken
        }
    }

    /// Whether the reader has picked their name and username ("Set up your profile"). Find people
    /// only lists readers who have, so the app asks new readers right after sign-up.
    func isOnboarded() async throws -> Bool {
        struct Row: Decodable { let onboarded_at: String? }
        let userId = try await currentUserId()
        let row: Row = try await client
            .from("profiles")
            .select("onboarded_at")
            .eq("id", value: userId.uuidString)
            .single()
            .execute()
            .value
        return row.onboarded_at != nil
    }

    /// Saves the name and username picked on "Set up your profile" and marks setup done, like the
    /// website's Welcome page. Throws `usernameTaken`.
    func completeProfile(username: String, displayName: String) async throws {
        let userId = try await currentUserId()
        struct Update: Encodable {
            let username: String
            let display_name: String
            let onboarded_at: String
        }
        do {
            try await client
                .from("profiles")
                .update(Update(
                    username: username,
                    display_name: displayName,
                    onboarded_at: ISO8601DateFormatter().string(from: Date())
                ))
                .eq("id", value: userId.uuidString)
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {
            throw AccountError.usernameTaken
        }
    }

    /// "How did you hear about Book Worms?" from Set up your profile, kept private to the reader
    /// (public.signup_answers). Optional, so callers ignore a failure.
    func saveHeardFrom(_ answer: HeardFrom) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let heard_from: String
            let answered_at: String
        }
        try await client
            .from("signup_answers")
            .upsert(Row(user_id: userId, heard_from: answer.rawValue, answered_at: ISO8601DateFormatter().string(from: Date())),
                    onConflict: "user_id")
            .execute()
    }

    /// Home's "Invite a friend or your club" card: has the reader logged any reading yet, and
    /// have they put the card away (on any device)?
    func invitePromptState() async throws -> (hasLogged: Bool, done: Bool) {
        struct Row: Decodable { let has_logged: Bool; let done: Bool }
        let row: Row = try await client.rpc("invite_prompt_state").single().execute().value
        return (row.has_logged, row.done)
    }

    /// Puts the invite card away for good, on the website too.
    func dismissInvitePrompt() async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let invite_prompt_done_at: String
        }
        try await client
            .from("signup_answers")
            .upsert(Row(user_id: userId, invite_prompt_done_at: ISO8601DateFormatter().string(from: Date())), onConflict: "user_id")
            .execute()
    }

    /// Whether the Make it yours walkthrough has been opened, on any device or the website.
    func hasSeenMakeItYours() async throws -> Bool {
        let userId = try await currentUserId()
        struct Row: Decodable { let make_it_yours_seen_at: String? }
        let rows: [Row] = try await client
            .from("signup_answers")
            .select("make_it_yours_seen_at")
            .eq("user_id", value: userId.uuidString)
            .execute()
            .value
        return rows.first?.make_it_yours_seen_at != nil
    }

    /// It has: it won't open by itself again.
    func saveMakeItYoursSeen() async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let make_it_yours_seen_at: String
        }
        try await client
            .from("signup_answers")
            .upsert(Row(user_id: userId, make_it_yours_seen_at: ISO8601DateFormatter().string(from: Date())), onConflict: "user_id")
            .execute()
    }

    func setFavoriteGenres(_ genres: [String]) async throws {
        let userId = try await currentUserId()
        try await client
            .from("profiles")
            .update(["favorite_genres": genres])
            .eq("id", value: userId.uuidString)
            .execute()
    }

    func setProfanityFilter(_ on: Bool) async throws {
        let userId = try await currentUserId()
        try await client
            .from("profiles")
            .update(["filter_profanity": on])
            .eq("id", value: userId.uuidString)
            .execute()
    }

    /// Keeps an image in avatars/<user id>/, points the profile at it and removes older ones.
    /// Pass nil for no picture. Gives back its address.
    func setAvatar(_ file: PictureFile?) async throws -> String? {
        let userId = try await currentUserId()
        let bucket = client.storage.from("avatars")
        var url: String?
        if let file {
            let path = "\(userId.uuidString.lowercased())/\(file.name)"
            _ = try await bucket.upload(path, data: file.data, options: FileOptions(contentType: file.contentType))
            url = try bucket.getPublicURL(path: path).absoluteString
        }
        try await client
            .from("profiles")
            .update(["avatar_url": url])
            .eq("id", value: userId.uuidString)
            .execute()
        try? await removeAvatars(except: file?.name)
        return url
    }

    /// After the bookplate was edited: when it is also your picture, draw the picture again, or
    /// go back to your initial if the bookplate was taken off.
    func refreshBookplatePicture(_ plate: Bookplate?) async throws {
        guard ProfilePicture.kind(of: try await myProfile()?.avatarUrl) == .bookplate else { return }
        guard let plate = BookplateRules.toStore(plate) else {
            _ = try await setAvatar(nil)
            return
        }
        if let file = await PictureFile.bookplate(plate) { _ = try await setAvatar(file) }
    }

    private func removeAvatars(except keep: String?) async throws {
        let folder = try await currentUserId().uuidString.lowercased()
        let bucket = client.storage.from("avatars")
        let files = try await bucket.list(path: folder)
        let stale = files.map(\.name).filter { $0 != keep }.map { "\(folder)/\($0)" }
        if !stale.isEmpty { _ = try await bucket.remove(paths: stale) }
    }

    func accountSettings() async throws -> AccountSettings? {
        let userId = try await currentUserId()
        let rows: [AccountSettings] = try await client
            .from("user_settings")
            .select(Reads.settingsColumns)
            .eq("user_id", value: userId.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func saveAccountSettings(_ settings: AccountSettings) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let settings: AccountSettings
            func encode(to encoder: Encoder) throws {
                try settings.encode(to: encoder)
                var c = encoder.container(keyedBy: Key.self)
                try c.encode(user_id, forKey: .userId)
            }
            enum Key: String, CodingKey { case userId = "user_id" }
        }
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, settings: settings), onConflict: "user_id")
            .execute()
    }

    /// Saves Night or Paper and the cover glow alone, from Customize your page.
    func saveAppLook(_ look: AppLook) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let theme: String
            let backdrop_style: String
            let backdrop_intensity: Int
        }
        try await client
            .from("user_settings")
            .upsert(
                Row(user_id: userId, theme: look.theme, backdrop_style: look.backdropStyle, backdrop_intensity: look.backdropIntensity),
                onConflict: "user_id"
            )
            .execute()
    }

    /// Saves the usage-stats switch alone, for the website and the app alike.
    func setShareUsageStats(_ on: Bool) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let share_usage_stats: Bool
        }
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, share_usage_stats: on), onConflict: "user_id")
            .execute()
    }

    /// Saves the "Picked for you" switch alone, for the website and the app alike.
    func setWeeklyPicks(_ on: Bool) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let weekly_picks: Bool
        }
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, weekly_picks: on), onConflict: "user_id")
            .execute()
    }

    /// Saves "Who can message me" alone, for the website and the app alike.
    func setMessagesFrom(_ who: String) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let messages_from: String
        }
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, messages_from: who), onConflict: "user_id")
            .execute()
    }

    /// Brings the account's settings onto this device when the app opens: appearance changed
    /// on the website, and the usage-stats switch.
    func syncDeviceSettings() async {
        let loaded: AccountSettings?
        do { loaded = try await accountSettings() } catch { return }
        var settings = loaded ?? .defaults
        // Before the switch was saved on the account it lived on each device. A device where
        // it was off tells the account once, instead of being switched back on by it.
        if !UsageStats.switchMoved {
            if UsageStats.isOff, settings.shareUsageStats {
                do { try await setShareUsageStats(false) } catch { return }
                settings.shareUsageStats = false
            }
            UsageStats.switchMoved = true
        }
        if loaded != nil {
            AppearancePrefs.store(settings)
        } else {
            UsageStats.mirrorAccountSwitch(on: settings.shareUsageStats)
            UserDefaults.standard.set(settings.weeklyPicks, forKey: AppearancePrefs.weeklyPicksKey)
        }
    }

    /// Everything the server stores about the reader, as the website's JSON export.
    func exportData() async throws -> URL {
        try await download("api/v1/me/export", name: "book-worms", ext: "json")
    }

    /// The reader's library as a Goodreads-format CSV, for Goodreads' "Import books"
    /// (StoryGraph and Hardcover take it too).
    func exportGoodreads() async throws -> URL {
        try await download("api/v1/me/export/goodreads", name: "book-worms-library", ext: "csv")
    }

    private func download(_ path: String, name: String, ext: String) async throws -> URL {
        let token = try await client.auth.session.accessToken
        var request = URLRequest(url: AppConfig.webURL.appending(path: path))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        let file = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(day).\(ext)")
        try data.write(to: file, options: .atomic)
        return file
    }

    /// Deletes the account for good (see delete_my_account in the database). Photos first,
    /// since storage can't be cleaned up from SQL.
    func deleteAccount() async throws {
        try? await removeAvatars(except: nil)
        try? await removeUnusedCovers(all: true)
        try await client.rpc("delete_my_account").execute()
    }

    /// Whether the account signs in with Apple, so deleting it should revoke Apple's tokens too.
    func usesSignInWithApple() async -> Bool {
        guard let user = try? await client.auth.session.user else { return false }
        if user.identities?.contains(where: { $0.provider == "apple" }) == true { return true }
        if case .array(let providers)? = user.appMetadata["providers"] {
            return providers.contains(.string("apple"))
        }
        return user.appMetadata["provider"] == .string("apple")
    }

    /// Best effort: asks the website to revoke Book Worms' Sign in with Apple tokens
    /// (Apple's rule for account deletion). Deletion goes ahead whatever happens here.
    func revokeSignInWithApple(authorizationCode: String) async {
        guard let body = try? JSONEncoder().encode(["authorization_code": authorizationCode]) else { return }
        _ = try? await webRequest("api/v1/me/apple-revoke", method: "POST", body: body)
    }
}

enum AccountError: LocalizedError {
    case usernameTaken

    var errorDescription: String? {
        switch self {
        case .usernameTaken: "That username is taken."
        }
    }
}
