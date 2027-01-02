// Made from src/lib/reads.ts by `npm run reads`. Don't edit this file by hand: change that
// one and run the command. The website's tests fail when the two differ.

package live.bookworms.rules

/**
 * What the Android app, the iPhone app and the website all ask the database for, written
 * once. What each list is for is said beside it in src/lib/reads.ts.
 */
object Reads {
    const val ACTIVITY_COLUMNS = "id, percent, format, created_at, user:profiles!progress_events_user_id_fkey(id, username, display_name, avatar_url), book:shown_book(id, title, authors, cover_url), cheers(emoji, from_user)"
    const val BOOK_CARD_COLUMNS = "id, title, authors, cover_url:shown_cover"
    const val BOOK_FIELDS = "id, title, subtitle, authors, published_year, page_count, series_name, series_position, series_count, hardcover_series_id"
    const val BOOK_PAGE_COLUMNS = "id, title, subtitle, authors, published_year, page_count, series_name, series_position, series_count, hardcover_series_id, cover_url:shown_cover, series_slug, comic_kind, issue_number, metron_series_id, collects_metron_ids, collects_label, gcd_id"
    const val BOOK_REVIEW_COLUMNS = "user_id, status, rating, review, review_has_spoilers, moods, pace, reviewed_at, profile:profiles(username, display_name, avatar_url)"
    const val CHEER_RECEIVED_COLUMNS = "id, emoji, created_at, from:profiles!cheers_from_user_fkey(id, username, display_name, avatar_url), event:progress_events(id, percent, book:shown_book(id, title, authors, cover_url)), achievement:user_achievements(id, key, level), copy:user_books(id, rating, review, book:shown_book(id, title, authors, cover_url)), shelf:collections(id, name)"
    const val CLUB_BOOK_COLUMNS = "id, status, book_id, started_at, finish_by, read_year, read_month, is_favorite, book:shown_book(id, title, authors, cover_url)"
    const val CLUB_INVITE_COLUMNS = "id, code, role, expires_at, max_uses, use_count, for_share"
    const val CLUB_LIBRARY_COLUMNS = "book_id, added_by, created_at, book:shown_book(id, title, authors, cover_url, published_year, standard_ebooks_id, gutenberg_id, librivox_id)"
    const val CLUB_LIBRARY_COPY_COLUMNS = "user_id, book_id, status, progress_percent, rating"
    const val CLUB_LIBRARY_LATEST_COLUMNS = "added_by, book:shown_book(title)"
    const val CLUB_LOOK_COLUMNS = "emblem, motto, color"
    const val CLUB_MEMBER_COLUMNS = "user_id, role, joined_at, profile:profiles(username, display_name, avatar_url)"
    const val CLUB_READ_COLUMNS = "id, status, club:clubs!inner(id, name)"
    const val CLUB_ROOM_COLUMNS = "room_shelf, room_keepsakes"
    const val COLLECTION_COLUMNS = "id, name, description, books:collection_books(user_book_id, added_at, position)"
    const val COMMENT_COLUMNS = "id, parent_id, passage_id, author_id, body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, hidden_at, author:profiles!comments_author_id_fkey(display_name, username, avatar_url), reactions:comment_reactions(kind, user_id)"
    const val DISCUSSION_BOOK_COLUMNS = "id, club_id, status, book_id, finish_by, book:shown_book!inner(id, title, subtitle, authors, published_year, page_count, series_name, series_position, series_count, hardcover_series_id, cover_url)"
    const val FRIEND_NOTE_COLUMNS = "id, kind, percent, body, created_at, reached_at, outcome, author:profiles!friend_notes_author_id_fkey(id, username, display_name, avatar_url), recipient:profiles!friend_notes_recipient_id_fkey(id, username, display_name, avatar_url), book:books(id, title, authors, cover_url:shown_cover)"
    const val FRIEND_QUOTE_COLUMNS = "id, created_at, user:profiles!quotes_user_id_fkey(id, username, display_name, avatar_url), book:shown_book(id, title, authors, cover_url)"
    const val FRIENDSHIP_COLUMNS = "id, requester_id, addressee_id, status, created_at, requester:profiles!friendships_requester_id_fkey(id, username, display_name, avatar_url), addressee:profiles!friendships_addressee_id_fkey(id, username, display_name, avatar_url)"
    const val GUESTBOOK_COLUMNS = "id, body, created_at, author:profiles!guestbook_entries_author_id_fkey(id, username, display_name, avatar_url, bookplate)"
    const val MEETING_COLUMNS = "id, club_id, club_book_id, title, starts_at, ends_at, timezone, location, video_url, notes, updated_at, rsvps:meeting_rsvps(user_id, response, profile:profiles(username, display_name, avatar_url)), club_book:club_books(book:books(id, title))"
    const val MY_CLUB_COLUMNS = "role, clubs!inner(id, name, description, club_memberships(count))"
    const val MY_PAGE_COLUMNS = "status_text, status_set_at, status_pinned, theme_note, backdrop, accent, heading_font, accent_color, backdrop_color, app_wide, card_style, card_color, panel_order, panels_hidden, favorite_authors, favorite_series, prompts, featured_review_id, featured_collection_id"
    const val MY_SHELF_COLUMNS = "id, book_id, status, format, total_pages, total_seconds, progress_percent, spoiler_shield, started_on, finished_on, updated_at, rating, review, review_has_spoilers, moods, pace, cover_url, own_series_name, own_series_position, own_genre, library_position, read_position, stack_id, stack_position, last_active_at"
    const val NEXT_MEETING_COLUMNS = "id, club_id, club_book_id, title, starts_at, club_book:club_books!inner(book_id)"
    const val NOMINATION_COLUMNS = "id, book_id, nominated_by, from_overlap, pitch, book:books!inner(id, title, subtitle, authors, published_year, page_count, series_name, series_position, series_count, hardcover_series_id, cover_url:shown_cover), nominator:profiles!round_nominations_nominated_by_fkey(username, display_name)"
    const val NOTIFICATION_COLUMNS = "id, kind, club_id, subject_id, data, created_at, updated_at, read_at"
    const val OPEN_ROUND_COLUMNS = "id, club_id, title, club:clubs!inner(name)"
    const val PAGE_THEME_COLUMNS = "backdrop, accent, heading_font, accent_color, backdrop_color, app_wide, card_style, card_color"
    const val PERSON = "id, username, display_name, avatar_url"
    const val PERSON_PAGE_COLUMNS = "id, username, display_name, avatar_url, bio, favorite_genres"
    const val POLL_COLUMNS = "id, question, allow_multiple, closes_at, closed_at, created_by, created_at, creator:profiles!polls_created_by_fkey(username, display_name), options:poll_options(id, label, position), votes:poll_votes(option_id, user_id)"
    const val READING_NOW_COLUMNS = "started_at, updated_at, via, user:profiles(id, username, display_name, avatar_url), book:shown_book(id, title, authors, cover_url)"
    const val READING_TIMER_COLUMNS = "user_book_id, started_at, paused_at, paused_seconds, user_book:user_books!inner(book_id, format, book:books!inner(title, authors))"
    const val REPORT_COLUMNS = "id, subject_type, subject_id, reason, details, status, created_at, reporter:profiles!reports_reporter_id_fkey(display_name)"
    const val REPORTED_COMMENT_COLUMNS = "id, club_book_id, parent_id, author_id, body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, hidden_at, author:profiles!comments_author_id_fkey(display_name, username, avatar_url)"
    const val ROUND_COLUMNS = "id, club_id, title, status, nominations_per_member, winner_book_id, created_at, closed_at"
    const val ROUND_PICK_COLUMNS = "winner_book_id, nominations:round_nominations(id)"
    const val ROUND_TURN_COLUMNS = "status, ballots:round_ballots(user_id), nominations:round_nominations(from_overlap)"
    const val SERIES_BOOK_COLUMNS = "id, title, cover_url, series_name, series_position"
    const val SETTINGS_COLUMNS = "theme, backdrop_style, backdrop_intensity, icon_size, default_format, progress_unit, default_spoiler_shield, shelf_visibility, friend_requests_from, messages_from, show_reading_now, share_usage_stats, weekly_picks"
    const val SHELF_BOOK_COLUMNS = "id, title, subtitle, authors, published_year, page_count, series_name, series_position, series_count, hardcover_series_id, cover_url, isbn13, comic_kind, subjects, subjects_checked_at"
    const val SHELF_COPY_COLUMNS = "id, book_id, status, format, total_pages, total_seconds, progress_percent, spoiler_shield, started_on, finished_on, updated_at, rating, review, review_has_spoilers, moods, pace, cover_url"
    const val SHELF_LOOK_COLUMNS = "bookcase_shelf, bookcase_back, bookcase_edge, bookcase_keepsakes, bookcase_keepsake_spots"
    const val TOP_BOOK_COLUMNS = "position, book:shown_book(id, title, authors, cover_url)"
}
