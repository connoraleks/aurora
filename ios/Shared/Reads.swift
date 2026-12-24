// Made from src/lib/reads.ts by `npm run reads`. Don't edit this file by hand: change that
// one and run the command. The website's tests fail when the two differ.

/// What the iPhone app and the website both ask the database for, written once. What each
/// list is for is said beside it in src/lib/reads.ts.
enum Reads {
    static let activityColumns = "id, percent, format, created_at, user:profiles!progress_events_user_id_fkey(id, username, display_name, avatar_url), book:shown_book(id, title, authors, cover_url), cheers(emoji, from_user)"
    static let bookCardColumns = "id, title, authors, cover_url:shown_cover"
    static let bookFields = "id, title, subtitle, authors, published_year, page_count, series_name, series_position, series_count, hardcover_series_id"
    static let bookReviewColumns = "user_id, status, rating, review, review_has_spoilers, moods, pace, reviewed_at, profile:profiles(username, display_name, avatar_url)"
    static let cheerReceivedColumns = "id, emoji, created_at, from:profiles!cheers_from_user_fkey(id, username, display_name, avatar_url), event:progress_events(id, percent, book:shown_book(id, title, authors, cover_url)), achievement:user_achievements(id, key, level)"
    static let clubBookColumns = "id, status, book_id, finish_by, book:shown_book(id, title, authors, cover_url)"
    static let clubInviteColumns = "id, code, role, expires_at, max_uses, use_count"
    static let clubMemberColumns = "user_id, role, joined_at, profile:profiles(username, display_name, avatar_url)"
    static let clubReadColumns = "id, status, club:clubs!inner(id, name)"
    static let collectionColumns = "id, name, description, books:collection_books(user_book_id, added_at, position)"
    static let commentColumns = "id, parent_id, author_id, body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, hidden_at, author:profiles!comments_author_id_fkey(display_name, username, avatar_url), reactions:comment_reactions(kind, user_id)"
    static let friendNoteColumns = "id, kind, percent, body, created_at, reached_at, outcome, author:profiles!friend_notes_author_id_fkey(id, username, display_name, avatar_url), recipient:profiles!friend_notes_recipient_id_fkey(id, username, display_name, avatar_url), book:books(id, title, authors, cover_url:shown_cover)"
    static let friendQuoteColumns = "id, created_at, user:profiles!quotes_user_id_fkey(id, username, display_name, avatar_url), book:shown_book(id, title, authors, cover_url)"
    static let friendshipColumns = "id, requester_id, addressee_id, status, created_at, requester:profiles!friendships_requester_id_fkey(id, username, display_name, avatar_url), addressee:profiles!friendships_addressee_id_fkey(id, username, display_name, avatar_url)"
    static let meetingColumns = "id, club_id, club_book_id, title, starts_at, ends_at, timezone, location, video_url, notes, updated_at, rsvps:meeting_rsvps(user_id, response, profile:profiles(username, display_name, avatar_url)), club_book:club_books(book:books(id, title))"
    static let myClubColumns = "role, clubs!inner(id, name, description, club_memberships(count))"
    static let myShelfColumns = "id, book_id, status, format, total_pages, total_seconds, progress_percent, spoiler_shield, started_on, finished_on, updated_at, rating, review, review_has_spoilers, moods, pace, cover_url, own_series_name, own_series_position, own_genre, library_position, read_position, stack_id, stack_position, last_active_at"
    static let notificationColumns = "id, kind, club_id, subject_id, data, created_at, updated_at, read_at"
    static let openRoundColumns = "id, club_id, title, club:clubs!inner(name)"
    static let person = "id, username, display_name, avatar_url"
    static let personPageColumns = "id, username, display_name, avatar_url, bio, favorite_genres"
    static let pollColumns = "id, question, allow_multiple, closes_at, closed_at, created_by, created_at, creator:profiles!polls_created_by_fkey(username, display_name), options:poll_options(id, label, position), votes:poll_votes(option_id, user_id)"
    static let readingNowColumns = "started_at, updated_at, via, user:profiles(id, username, display_name, avatar_url), book:shown_book(id, title, authors, cover_url)"
    static let readingTimerColumns = "user_book_id, started_at, paused_at, paused_seconds, user_book:user_books!inner(book_id, format, book:books!inner(title, authors))"
    static let reportColumns = "id, subject_type, subject_id, reason, details, status, created_at, reporter:profiles!reports_reporter_id_fkey(display_name)"
    static let reportedCommentColumns = "id, club_book_id, parent_id, author_id, body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, hidden_at, author:profiles!comments_author_id_fkey(display_name, username, avatar_url)"
    static let roundColumns = "id, club_id, title, status, nominations_per_member, winner_book_id, created_at, closed_at"
    static let seriesBookColumns = "id, title, cover_url, series_name, series_position"
    static let settingsColumns = "theme, backdrop_style, backdrop_intensity, icon_size, default_format, progress_unit, default_spoiler_shield, shelf_visibility, friend_requests_from, show_reading_now, share_usage_stats, weekly_picks"
    static let shelfBookColumns = "id, title, subtitle, authors, published_year, page_count, series_name, series_position, series_count, hardcover_series_id, cover_url, isbn13, comic_kind, subjects, subjects_checked_at"
    static let shelfCopyColumns = "id, book_id, status, format, total_pages, total_seconds, progress_percent, spoiler_shield, started_on, finished_on, updated_at, rating, review, review_has_spoilers, moods, pace, cover_url"
    static let topBookColumns = "position, book:shown_book(id, title, authors, cover_url)"
}
