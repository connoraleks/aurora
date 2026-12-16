import Foundation
import Supabase

/// Status line, theme, theme book, Top 8 and guestbook. Who sees what is the database's
/// call (profile_space(), guestbook_entries RLS); nothing here filters.
extension AuroraAPI {
    /// Someone's page as the viewer may see it. Empty across a block or before the migration.
    func profileSpace(userId: UUID) async throws -> ProfileSpace {
        struct Params: Encodable { let p_user: UUID }
        let space: ProfileSpace? = try await client.rpc("profile_space", params: Params(p_user: userId)).execute().value
        return space ?? .empty
    }

    /// The newest notes on someone's page.
    func guestbook(profileId: UUID, limit: Int = 30) async throws -> [GuestbookNote] {
        try await client
            .from("guestbook_entries")
            .select("id, body, created_at, author:profiles!guestbook_entries_author_id_fkey(id, username, display_name, avatar_url)")
            .eq("profile_id", value: profileId.uuidString)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    /// Leaves a note on a friend's page. Throws the words to show when it's refused.
    func signGuestbook(profileId: UUID, body: String) async throws {
        struct Row: Encodable { let profile_id: UUID; let body: String }
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SocialError.message("Write a note first.") }
        do {
            try await client.from("guestbook_entries")
                .insert(Row(profile_id: profileId, body: String(text.prefix(ProfileSpaceRules.guestbookMax))), returning: .minimal)
                .execute()
        } catch {
            throw SocialError.message(ProfileSpaceRules.guestbookError(String(describing: error)))
        }
    }

    /// Your own note, or any note on your page.
    func deleteGuestbookNote(_ id: UUID) async throws {
        try await client.from("guestbook_entries").delete().eq("id", value: id.uuidString).execute()
    }

    /// Your page's settings for the editor.
    func myPageSettings() async throws -> MyPageSettings {
        let me = try await currentUserId()
        struct PageRow: Decodable {
            let status_text: String?
            let status_set_at: String?
            let status_pinned: Bool
            let backdrop: String
            let accent: String
            let heading_font: String
            let accent_color: String?
            let backdrop_color: String?
            let app_wide: Bool?
            let theme_note: String?
            let theme_book: SpaceBook?
        }
        struct TopRow: Decodable { let book: SpaceBook? }
        async let pages: [PageRow] = client
            .from("profile_pages")
            .select("status_text, status_set_at, status_pinned, backdrop, accent, heading_font, accent_color, backdrop_color, app_wide, theme_note, theme_book:books(id, title, authors, cover_url)")
            .eq("user_id", value: me.uuidString)
            .limit(1)
            .execute()
            .value
        async let tops: [TopRow] = client
            .from("top_books")
            .select("book:books(id, title, authors, cover_url)")
            .eq("user_id", value: me.uuidString)
            .order("position")
            .execute()
            .value
        let (page, top) = try await (pages.first, tops)
        var settings = MyPageSettings()
        if let page {
            settings.statusText = page.status_text ?? ""
            settings.statusSetAt = page.status_set_at
            settings.statusPinned = page.status_pinned
            settings.theme = PageTheme(
                rawBackdrop: page.backdrop,
                rawAccent: page.accent,
                rawFont: page.heading_font,
                accentColor: page.accent_color,
                backdropColor: page.backdrop_color
            )
            settings.appWide = page.app_wide ?? true
            settings.themeBook = page.theme_book
            settings.themeNote = page.theme_note ?? ""
        }
        settings.topBooks = top.compactMap(\.book)
        return settings
    }

    /// Your theme and whether it reaches the whole app, for AppThemeStore. Nil before you
    /// ever saved a page (the app's own look).
    func myAppTheme() async throws -> (theme: PageTheme, appWide: Bool)? {
        let me = try await currentUserId()
        struct Row: Decodable {
            let backdrop: String
            let accent: String
            let heading_font: String
            let accent_color: String?
            let backdrop_color: String?
            let app_wide: Bool?
        }
        let rows: [Row] = try await client
            .from("profile_pages")
            .select("backdrop, accent, heading_font, accent_color, backdrop_color, app_wide")
            .eq("user_id", value: me.uuidString)
            .limit(1)
            .execute()
            .value
        guard let row = rows.first else { return nil }
        let theme = PageTheme(rawBackdrop: row.backdrop, rawAccent: row.accent, rawFont: row.heading_font, accentColor: row.accent_color, backdropColor: row.backdrop_color)
        return (theme, row.app_wide ?? true)
    }

    /// Saves everything on Customize your page at once.
    func saveMyPage(_ s: MyPageSettings) async throws {
        let me = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let status_text: String?
            let status_pinned: Bool
            let backdrop: String
            let accent: String
            let heading_font: String
            let accent_color: String?
            let backdrop_color: String?
            let app_wide: Bool
            let theme_book_id: UUID?
            let theme_note: String?
        }
        struct Params: Encodable { let p_books: [UUID] }
        let status = ProfileSpaceRules.cleanLine(s.statusText, max: ProfileSpaceRules.statusMax)
        let note = ProfileSpaceRules.cleanLine(s.themeNote, max: ProfileSpaceRules.themeNoteMax)
        let row = Row(
            user_id: me,
            status_text: status.isEmpty ? nil : status,
            status_pinned: !status.isEmpty && s.statusPinned,
            backdrop: s.theme.backdrop.rawValue,
            accent: s.theme.accent.rawValue,
            heading_font: s.theme.font.rawValue,
            accent_color: s.theme.accent == .custom ? s.theme.accentColor : nil,
            backdrop_color: s.theme.backdrop == .custom ? s.theme.backdropColor : nil,
            app_wide: s.appWide,
            theme_book_id: s.themeBook?.id,
            theme_note: s.themeBook == nil || note.isEmpty ? nil : note
        )
        async let page = client.from("profile_pages").upsert(row, onConflict: "user_id").execute()
        async let top = client.rpc("set_top_books", params: Params(p_books: Array(s.topBooks.prefix(ProfileSpaceRules.topBooksMax).map(\.id)))).execute()
        _ = try await (page, top)
    }
}
