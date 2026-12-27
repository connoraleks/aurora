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
        func notes(_ author: String) async throws -> [GuestbookNote] {
            try await client
                .from("guestbook_entries")
                .select("id, body, created_at, author:profiles!guestbook_entries_author_id_fkey(\(author))")
                .eq("profile_id", value: profileId.uuidString)
                .order("created_at", ascending: false)
                .limit(limit)
                .execute()
                .value
        }
        let author = "id, username, display_name, avatar_url"
        // Before the bookplate migration is live that column doesn't exist: read the notes as before.
        do {
            return try await notes(author + ", bookplate")
        } catch {
            return try await notes(author)
        }
    }

    /// Someone's bookplate: nil when they have none, across a block, or one this app can't
    /// draw. Throws before the bookplate migration is live.
    func bookplate(userId: UUID) async throws -> Bookplate? {
        struct Row: Decodable { let bookplate: Lossy<Bookplate>? }
        let rows: [Row] = try await client
            .from("profiles")
            .select("bookplate")
            .eq("id", value: userId.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first?.bookplate?.value
    }

    /// Saves your bookplate, or removes it (nil). Throws the words to show when it can't be printed.
    func setBookplate(_ plate: Bookplate?) async throws {
        if let problem = BookplateRules.problem(plate) { throw SocialError.message(problem) }
        let me = try await currentUserId()
        struct Update: Encodable {
            let bookplate: Bookplate?
            enum CodingKeys: String, CodingKey { case bookplate }
            // Written by hand so a removed bookplate is sent as null.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(bookplate, forKey: .bookplate)
            }
        }
        try await client
            .from("profiles")
            .update(Update(bookplate: BookplateRules.toStore(plate)))
            .eq("id", value: me.uuidString)
            .execute()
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

    /// Your cards' look, read apart so a page keeps its theme until that migration is live.
    private static let cardColumns = ", card_style, card_color"
    /// Postgres: that column doesn't exist.
    private static let undefinedColumn = "42703"

    /// Your page's settings for the editor. Its theme book and Top 8 carry the covers your page
    /// shows (your own copy's, when you chose one): the database answers that (shown_cover,
    /// shown_book), so nothing here swaps covers.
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
            // Your cards' look; absent before that migration is live.
            let card_style: String?
            let card_color: String?
            let app_wide: Bool?
            let theme_note: String?
            let theme_book: SpaceBook?
            // Showcases and favorites; absent before that migration is live.
            let panel_order: [String]?
            let panels_hidden: [String]?
            let favorite_authors: [String]?
            let favorite_series: [String]?
            let prompts: [Lossy<PromptAnswer>]?
            let featured_review_id: UUID?
            let featured_collection_id: UUID?
        }
        struct TopRow: Decodable { let book: SpaceBook? }
        let columns = "status_text, status_set_at, status_pinned, backdrop, accent, heading_font, accent_color, backdrop_color, app_wide, theme_note, theme_book:books(id, title, authors, cover_url:shown_cover)"
        let showcase = ", panel_order, panels_hidden, favorite_authors, favorite_series, prompts, featured_review_id, featured_collection_id"
        func pages(_ select: String) async throws -> [PageRow] {
            try await client.from("profile_pages").select(select).eq("user_id", value: me.uuidString).limit(1).execute().value
        }
        async let tops: [TopRow] = client
            .from("top_books")
            .select(Reads.topBookColumns)
            .eq("user_id", value: me.uuidString)
            .order("position")
            .execute()
            .value
        async let profile = editableProfile()
        // Throws before the bookplate migration is live: the editor then leaves the section out.
        async let plate = bookplate(userId: me)
        // Throws before the shelf look migration is live: the editor then leaves that section out.
        async let shelfLook = myShelfLookSettings(userId: me)
        // Night or Paper and the cover glow. No row yet: what this device shows.
        async let account = accountSettings()
        // Before the showcase migration is live those columns don't exist: read the page as before.
        var showcaseReady = true
        // The same for the cards migration, which came after it.
        var cardsReady = true
        let page: PageRow?
        do {
            do {
                page = try await pages(columns + showcase + Self.cardColumns).first
            } catch let error as PostgrestError where error.code == Self.undefinedColumn {
                cardsReady = false
                page = try await pages(columns + showcase).first
            }
        } catch {
            cardsReady = false
            showcaseReady = false
            page = try await pages(columns).first
        }
        let top = try await tops
        var settings = MyPageSettings()
        settings.showcaseReady = showcaseReady
        settings.cardsReady = cardsReady
        if let page {
            settings.statusText = page.status_text ?? ""
            settings.statusSetAt = page.status_set_at
            settings.statusPinned = page.status_pinned
            settings.theme = PageTheme(
                rawBackdrop: page.backdrop,
                rawAccent: page.accent,
                rawFont: page.heading_font,
                accentColor: page.accent_color,
                backdropColor: page.backdrop_color,
                rawCards: page.card_style,
                cardColor: page.card_color
            )
            settings.appWide = page.app_wide ?? true
            settings.themeBook = page.theme_book
            settings.themeNote = page.theme_note ?? ""
            settings.panels = ProfileShowcaseRules.resolvePanels(order: page.panel_order ?? [], hidden: page.panels_hidden ?? [])
            settings.favoriteAuthors = ProfileShowcaseRules.cleanNames(page.favorite_authors ?? [])
            settings.favoriteSeries = ProfileShowcaseRules.cleanNames(page.favorite_series ?? [])
            settings.prompts = ProfileShowcaseRules.cleanPrompts((page.prompts ?? []).compactMap(\.value))
            settings.featuredReviewId = page.featured_review_id
            settings.featuredShelfId = page.featured_collection_id
        }
        let mine = try? await profile
        settings.favoriteGenres = mine?.favoriteGenres ?? []
        settings.displayName = mine?.displayName ?? ""
        do {
            settings.bookplate = try await plate
            settings.bookplateReady = true
        } catch {
            settings.bookplateReady = false
        }
        if let found = try? await shelfLook {
            settings.shelfLook = found.look
            settings.keepsakesEarned = found.earned
            settings.shelfLookReady = true
            settings.shelfBackReady = found.backReady
            settings.shelfEdgeReady = found.edgeReady
        }
        // When it can't be read the editor leaves these out, so a save never resets them.
        do { settings.look = try await account?.look ?? AppearancePrefs.deviceLook } catch { settings.look = nil }
        settings.topBooks = top.compactMap(\.book)
        return settings
    }

    /// Your shelf style, its back and the keepsakes set out, with the keepsakes your stamps have
    /// earned. Throws before the shelf look migration is live; `backReady` and
    /// `edgeReady` are false before the shelf back's and the shelf edge's are.
    func myShelfLookSettings(userId: UUID) async throws -> (look: ShelfLook, earned: [Keepsake], backReady: Bool, edgeReady: Bool) {
        struct Stamp: Decodable { let key: String }
        struct Row: Decodable {
            let look: ShelfLook
            let hasBack: Bool
            let hasEdge: Bool
            private enum Key: String, CodingKey { case back = "bookcase_back", edge = "bookcase_edge" }
            init(from decoder: Decoder) throws {
                look = try ShelfLook(from: decoder)
                let columns = try? decoder.container(keyedBy: Key.self)
                hasBack = columns?.contains(.back) ?? false
                hasEdge = columns?.contains(.edge) ?? false
            }
        }
        async let rows: [Row] = client
            .from("user_settings")
            // Every column: the keepsakes' spots too once that migration is live, without
            // failing before it is.
            .select("*")
            .eq("user_id", value: userId.uuidString)
            .limit(1)
            .execute()
            .value
        async let stamps: [Stamp] = client.from("user_achievements").select("key").eq("user_id", value: userId.uuidString).execute().value
        let earned = ShelfLook.earned(stamps: ((try? await stamps) ?? []).map(\.key))
        let row = try await rows.first
        var look = row?.look ?? ShelfLook()
        // A keepsake only stands while its stamp is held.
        look.keepsakes = look.keepsakes.filter { earned.contains($0) }
        var backReady = row?.hasBack ?? false, edgeReady = row?.hasEdge ?? false
        if row == nil {
            // No settings saved yet, so no row to look at: ask for the columns themselves.
            backReady = (try? await client.from("user_settings").select("bookcase_back").limit(1).execute()) != nil
            edgeReady = (try? await client.from("user_settings").select("bookcase_edge").limit(1).execute()) != nil
        }
        return (look, earned, backReady, edgeReady)
    }

    /// Saves your shelf style and keepsakes. Keepsakes must be earned (the profile leaves out
    /// any that aren't, whatever is stored).
    /// The back and the edge are written only once their migrations are live (`backReady`, `edgeReady`).
    func saveShelfLook(_ look: ShelfLook, earned: [Keepsake], backReady: Bool, edgeReady: Bool) async throws {
        if let problem = look.problem(earned: earned) { throw SocialError.message(problem) }
        struct Row: Encodable {
            let user_id: UUID
            let bookcase_shelf: String
            /// Left out of the row when nil.
            let bookcase_back: String?
            let bookcase_edge: String?
            let bookcase_keepsakes: [String]
        }
        let row = Row(
            user_id: try await currentUserId(), bookcase_shelf: look.shelf.rawValue,
            bookcase_back: backReady ? look.back.rawValue : nil, bookcase_edge: edgeReady ? look.edge.rawValue : nil,
            bookcase_keepsakes: look.keepsakes.map(\.rawValue)
        )
        try await client.from("user_settings").upsert(row, onConflict: "user_id", returning: .minimal).execute()
    }

    /// Stands your books on other boards, leaving the back and your keepsakes as they are.
    /// Matches the website's setShelfStyleAction.
    func setShelfStyle(_ style: ShelfLook.Style) async throws {
        struct Row: Encodable {
            let user_id: UUID
            let bookcase_shelf: String
        }
        let row = Row(user_id: try await currentUserId(), bookcase_shelf: style.rawValue)
        try await client.from("user_settings").upsert(row, onConflict: "user_id", returning: .minimal).execute()
    }

    /// Moves one of your keepsakes to a spot on a shelf, or back to finding its own (nil).
    /// The same on your Library and your profile. Matches the website's moveKeepsakeAction.
    func moveKeepsake(_ keepsake: Keepsake, to spot: ShelfLook.Spot?) async throws {
        let me = try await currentUserId()
        struct Spots: Decodable { let bookcase_keepsake_spots: [String: ShelfLook.Lenient]? }
        let rows: [Spots] = try await client.from("user_settings").select("bookcase_keepsake_spots")
            .eq("user_id", value: me.uuidString).limit(1).execute().value
        let current = ShelfLook(spots: rows.first?.bookcase_keepsake_spots.map(ShelfLook.cleanSpots) ?? [:])
        let moved = current.moving(keepsake, to: spot).spots
        struct Row: Encodable {
            let user_id: UUID
            let bookcase_keepsake_spots: [String: ShelfLook.Spot]
        }
        let row = Row(user_id: me, bookcase_keepsake_spots: Dictionary(uniqueKeysWithValues: moved.map { ($0.key.rawValue, $0.value) }))
        try await client.from("user_settings").upsert(row, onConflict: "user_id", returning: .minimal).execute()
    }

    /// Sets one of your keepsakes out on your shelf, or puts it away, keeping the rest as they
    /// are. Only earned ones, six at most. Matches the website's setKeepsakeAction.
    func setKeepsake(_ keepsake: Keepsake, on: Bool) async throws {
        let found = try await myShelfLookSettings(userId: try await currentUserId())
        switch found.look.toggling(keepsake, on: on, earned: found.earned) {
        case .failure(let why): throw SocialError.message(why.message)
        case .success(let next):
            struct Row: Encodable {
                let user_id: UUID
                let bookcase_keepsakes: [String]
            }
            let row = Row(user_id: try await currentUserId(), bookcase_keepsakes: next.keepsakes.map(\.rawValue))
            try await client.from("user_settings").upsert(row, onConflict: "user_id", returning: .minimal).execute()
        }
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
            let card_style: String?
            let card_color: String?
            let app_wide: Bool?
        }
        let columns = "backdrop, accent, heading_font, accent_color, backdrop_color, app_wide"
        let page = { [client] (select: String) in
            client.from("profile_pages").select(select).eq("user_id", value: me.uuidString).limit(1)
        }
        let rows: [Row]
        do {
            rows = try await page(columns + Self.cardColumns).execute().value
        } catch let error as PostgrestError where error.code == Self.undefinedColumn {
            rows = try await page(columns).execute().value
        }
        guard let row = rows.first else { return nil }
        let theme = PageTheme(
            rawBackdrop: row.backdrop, rawAccent: row.accent, rawFont: row.heading_font,
            accentColor: row.accent_color, backdropColor: row.backdrop_color,
            rawCards: row.card_style, cardColor: row.card_color
        )
        return (theme, row.app_wide ?? true)
    }

    /// Saves everything on Customize your page at once. `look` (Night or Paper and the cover glow)
    /// only when it changed, so this phone never overwrites a change made on the website.
    func saveMyPage(_ s: MyPageSettings, look: AppLook? = nil) async throws {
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
            /// Your cards' look: left out of the request before that migration is live.
            var cards: Cards?
            /// Showcases and favorites: left out of the request before that migration is live.
            var showcase: Showcase?

            struct Cards {
                let card_style: String
                let card_color: String?
            }

            struct Showcase {
                let panel_order: [String]
                let panels_hidden: [String]
                let favorite_authors: [String]
                let favorite_series: [String]
                let prompts: [PromptAnswer]
                let featured_review_id: UUID?
                let featured_collection_id: UUID?
            }

            enum CodingKeys: String, CodingKey {
                case user_id, status_text, status_pinned, backdrop, accent, heading_font, accent_color, backdrop_color, app_wide, theme_book_id, theme_note
                case card_style, card_color
                case panel_order, panels_hidden, favorite_authors, favorite_series, prompts, featured_review_id, featured_collection_id
            }

            // Written by hand so a cleared value is sent as null (an upsert must overwrite it).
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(user_id, forKey: .user_id)
                try c.encode(status_text, forKey: .status_text)
                try c.encode(status_pinned, forKey: .status_pinned)
                try c.encode(backdrop, forKey: .backdrop)
                try c.encode(accent, forKey: .accent)
                try c.encode(heading_font, forKey: .heading_font)
                try c.encode(accent_color, forKey: .accent_color)
                try c.encode(backdrop_color, forKey: .backdrop_color)
                try c.encode(app_wide, forKey: .app_wide)
                try c.encode(theme_book_id, forKey: .theme_book_id)
                try c.encode(theme_note, forKey: .theme_note)
                if let cards {
                    try c.encode(cards.card_style, forKey: .card_style)
                    try c.encode(cards.card_color, forKey: .card_color)
                }
                guard let showcase else { return }
                try c.encode(showcase.panel_order, forKey: .panel_order)
                try c.encode(showcase.panels_hidden, forKey: .panels_hidden)
                try c.encode(showcase.favorite_authors, forKey: .favorite_authors)
                try c.encode(showcase.favorite_series, forKey: .favorite_series)
                try c.encode(showcase.prompts, forKey: .prompts)
                try c.encode(showcase.featured_review_id, forKey: .featured_review_id)
                try c.encode(showcase.featured_collection_id, forKey: .featured_collection_id)
            }
        }
        struct Params: Encodable { let p_books: [UUID] }
        // Checked first, so nothing is saved when the bookplate can't be.
        if s.bookplateReady, let problem = BookplateRules.problem(s.bookplate) { throw SocialError.message(problem) }
        if s.shelfLookReady, let problem = s.shelfLook.problem(earned: s.keepsakesEarned) { throw SocialError.message(problem) }
        let status = ProfileSpaceRules.cleanLine(s.statusText, max: ProfileSpaceRules.statusMax)
        let note = ProfileSpaceRules.cleanLine(s.themeNote, max: ProfileSpaceRules.themeNoteMax)
        let panels = ProfileShowcaseRules.panelsToStore(s.panels)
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
            theme_note: s.themeBook == nil || note.isEmpty ? nil : note,
            cards: s.cardsReady
                ? Row.Cards(card_style: s.theme.cards.rawValue, card_color: s.theme.cards == .custom ? s.theme.cardColor : nil)
                : nil,
            showcase: s.showcaseReady
                ? Row.Showcase(
                    panel_order: panels.order,
                    panels_hidden: panels.hidden,
                    favorite_authors: ProfileShowcaseRules.cleanNames(s.favoriteAuthors),
                    favorite_series: ProfileShowcaseRules.cleanNames(s.favoriteSeries),
                    prompts: ProfileShowcaseRules.cleanPrompts(s.prompts),
                    featured_review_id: s.featuredReviewId,
                    featured_collection_id: s.featuredShelfId
                )
                : nil
        )
        async let page = client.from("profile_pages").upsert(row, onConflict: "user_id").execute()
        async let top = client.rpc("set_top_books", params: Params(p_books: Array(s.topBooks.prefix(ProfileSpaceRules.topBooksMax).map(\.id)))).execute()
        _ = try await (page, top)
        // Favorite genres live on your profile (Settings edits the same list).
        if s.showcaseReady { try await setFavoriteGenres(Array(s.favoriteGenres.prefix(ProfileShowcaseRules.genresMax))) }
        // So does your bookplate.
        if s.bookplateReady {
            try await setBookplate(s.bookplate)
            // Your picture is a copy of it when you chose to use it. Your page is saved either way.
            try? await refreshBookplatePicture(s.bookplate)
        }
        // Your shelf style and keepsakes live with your other bookcase settings.
        if s.shelfLookReady { try await saveShelfLook(s.shelfLook, earned: s.keepsakesEarned, backReady: s.shelfBackReady, edgeReady: s.shelfEdgeReady) }
        if let look { try await saveAppLook(look) }
    }
}
