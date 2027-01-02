import { SHOWN_COVER } from "./shown-book";

/**
 * What the website and the iPhone app both ask the database for, written once.
 *
 * Each list here is the columns of one thing the apps show (a meeting, a friendship, a
 * comment). The website uses the constant; the iPhone uses the same list from
 * ios/Shared/Reads.swift, which is made from this file (`npm run reads`) and checked against
 * it by reads.test.ts. So a column added here reaches both apps, and neither can drift.
 *
 * When both apps read the same thing, put its list here, not in each app. The check in
 * shared-reads.test.ts fails when the same list is typed out in both.
 *
 * Names: SOMETHING_COLUMNS here is Reads.somethingColumns on the iPhone.
 */

export { SETTINGS_COLUMNS } from "@/domain/settings";

/** A person, as shown beside anything they did. */
export const PERSON = "id, username, display_name, avatar_url";

/** A person's page: who they are, in their own words. */
export const PERSON_PAGE_COLUMNS = `${PERSON}, bio, favorite_genres`;

/** The book a reader's or a club's row is about, wearing the cover they show (see shown-book.ts). */
const SHOWN_BOOK = "book:shown_book(id, title, authors, cover_url)";

/** One of someone's Top 8 books, wearing their cover. */
export const TOP_BOOK_COLUMNS = `position, ${SHOWN_BOOK}`;

/** Your page's theme, and whether it colors your whole app. */
export const PAGE_THEME_COLUMNS = "backdrop, accent, heading_font, accent_color, backdrop_color, app_wide, card_style, card_color";

/** Your page as you customize it: its status, theme, layout and favorites. Each app adds the theme book. */
export const MY_PAGE_COLUMNS = `status_text, status_set_at, status_pinned, theme_note, ${PAGE_THEME_COLUMNS}, panel_order, panels_hidden, favorite_authors, favorite_series, prompts, featured_review_id, featured_collection_id`;

/** Your bookcase's look: its shelves and the keepsakes set out on them. */
export const SHELF_LOOK_COLUMNS = "bookcase_shelf, bookcase_back, bookcase_edge, bookcase_keepsakes, bookcase_keepsake_spots";

/** A note on someone's page, with its writer and their bookplate. */
export const GUESTBOOK_COLUMNS = `id, body, created_at, author:profiles!guestbook_entries_author_id_fkey(${PERSON}, bookplate)`;

/** A book on its own, wearing your cover when you have it: a duel's book, a book to add to a stack. */
export const BOOK_CARD_COLUMNS = `id, title, authors, ${SHOWN_COVER}`;

/** A book's own fields, without a cover: each read adds the cover it should show. */
export const BOOK_FIELDS =
  "id, title, subtitle, authors, published_year, page_count, series_name, series_position, series_count, hardcover_series_id";

/**
 * A book for its own page: its fields, your cover when you have it, its series link, what kind
 * of comic it is and, for a trade, the single issues it collects. The iPhone gets the rest of
 * the page from the website and reads this row for the series line and the comic details.
 */
export const BOOK_PAGE_COLUMNS = `${BOOK_FIELDS}, ${SHOWN_COVER}, series_slug, comic_kind, issue_number, metron_series_id, collects_metron_ids, collects_label, gcd_id`;

/**
 * The book under a bookcase's row, with its comic kind (the Books / Comics filter) and genres
 * (Group by Genre). The website asks for it through shown_book, so cover_url is the cover to
 * show. The iPhone's own library asks the catalog (books) and picks between that cover and
 * the copy's own (ShelfEntry.coverUrl), as it did before shown_book.
 */
export const SHELF_BOOK_COLUMNS = `${BOOK_FIELDS}, cover_url, isbn13, comic_kind, subjects, subjects_checked_at`;

/** A copy on a reader's shelf: where they are in it and what they said about it. */
export const SHELF_COPY_COLUMNS =
  "id, book_id, status, format, total_pages, total_seconds, progress_percent, spoiler_shield, started_on, finished_on, updated_at, rating, review, review_has_spoilers, moods, pace, cover_url";

/**
 * A row of your own Library: the copy, your fixes for it (series, genre) and where you put it
 * (your order in a section and on the Read shelf, its stack and its place there). Everything
 * the Library needs about a copy, in one request on both apps.
 */
export const MY_SHELF_COLUMNS = `${SHELF_COPY_COLUMNS}, own_series_name, own_series_position, own_genre, library_position, read_position, stack_id, stack_position, last_active_at`;

/**
 * A book of a series you don't have yet (the gaps in a series row). The catalog's cover on
 * purpose: you have no copy of it to choose a cover for.
 */
export const SERIES_BOOK_COLUMNS = "id, title, cover_url, series_name, series_position";

/** What readers you can see said about a book: the reviews on its page. */
export const BOOK_REVIEW_COLUMNS =
  "user_id, status, rating, review, review_has_spoilers, moods, pace, reviewed_at, profile:profiles(username, display_name, avatar_url)";

/** Your reading timer, with the book it is timing. */
export const READING_TIMER_COLUMNS =
  "user_book_id, started_at, paused_at, paused_seconds, user_book:user_books!inner(book_id, format, book:books!inner(title, authors))";

/** One of your shelves (a collection) with the books on it. */
export const COLLECTION_COLUMNS = "id, name, description, books:collection_books(user_book_id, added_at, position)";

/** A notification in your list. */
export const NOTIFICATION_COLUMNS = "id, kind, club_id, subject_id, data, created_at, updated_at, read_at";

// Friends

/** A friendship or a request, with both people. */
export const FRIENDSHIP_COLUMNS = `id, requester_id, addressee_id, status, created_at, requester:profiles!friendships_requester_id_fkey(${PERSON}), addressee:profiles!friendships_addressee_id_fkey(${PERSON})`;

/** A line of the friends feed: someone's progress in a book, with the cheers it got. */
export const ACTIVITY_COLUMNS = `id, percent, format, created_at, user:profiles!progress_events_user_id_fkey(${PERSON}), ${SHOWN_BOOK}, cheers(emoji, from_user)`;

/** Someone reading right now. */
export const READING_NOW_COLUMNS = `started_at, updated_at, via, user:profiles(${PERSON}), ${SHOWN_BOOK}`;

/** A cheer you received, with what it was for. */
export const CHEER_RECEIVED_COLUMNS = `id, emoji, created_at, from:profiles!cheers_from_user_fkey(${PERSON}), event:progress_events(id, percent, ${SHOWN_BOOK}), achievement:user_achievements(id, key, level), copy:user_books(id, rating, review, ${SHOWN_BOOK}), shelf:collections(id, name)`;

/** A quote a friend saved, for the friends feed. */
export const FRIEND_QUOTE_COLUMNS = `id, created_at, user:profiles!quotes_user_id_fkey(${PERSON}), ${SHOWN_BOOK}`;

/** A note or a recommendation between two friends, with its book. */
export const FRIEND_NOTE_COLUMNS = `id, kind, percent, body, created_at, reached_at, outcome, author:profiles!friend_notes_author_id_fkey(${PERSON}), recipient:profiles!friend_notes_recipient_id_fkey(${PERSON}), book:books(id, title, authors, ${SHOWN_COVER})`;

// Clubs

/** A club you belong to, with how many members it has. */
export const MY_CLUB_COLUMNS = "role, clubs!inner(id, name, description, club_memberships(count))";

/** A member of a club. */
export const CLUB_MEMBER_COLUMNS = "user_id, role, joined_at, profile:profiles(username, display_name, avatar_url)";

/** An invite link of a club. */
export const CLUB_INVITE_COLUMNS = "id, code, role, expires_at, max_uses, use_count, for_share";

/** A book a club is reading or has read, wearing the club's cover. */
export const CLUB_BOOK_COLUMNS = `id, status, book_id, started_at, finish_by, read_year, read_month, is_favorite, ${SHOWN_BOOK}`;

/** A free book in a club's library, wearing the club's cover when it reads the book too, with where its free editions are. */
export const CLUB_LIBRARY_COLUMNS =
  "book_id, added_by, created_at, book:shown_book(id, title, authors, cover_url, published_year, standard_ebooks_id, gutenberg_id, librivox_id)";

/** The latest book in a club's library, for the line on the club page. */
export const CLUB_LIBRARY_LATEST_COLUMNS = "added_by, book:shown_book(title)";

/** A clubmate's copy of a book on the shelf: who is reading what, and where you are yourself. */
export const CLUB_LIBRARY_COPY_COLUMNS = "user_id, book_id, status, progress_percent, rating";

/** A club's color, emblem and motto. */
export const CLUB_LOOK_COLUMNS = "emblem, motto, color";

/** How a club's room is decorated: its shelf and the keepsakes on it. */
export const CLUB_ROOM_COLUMNS = "room_shelf, room_keepsakes";

/** Which of your clubs read a book: the line on the book's page. */
export const CLUB_READ_COLUMNS = "id, status, club:clubs!inner(id, name)";

/** The book a club's discussion is about, wearing the club's cover, with the day to finish it by. */
export const DISCUSSION_BOOK_COLUMNS = `id, club_id, status, book_id, finish_by, book:shown_book!inner(${BOOK_FIELDS}, cover_url)`;

/**
 * A coming meeting about a book, for the book's page. The website finds it by the book
 * (through club_book); the iPhone by the club reads it already loaded (club_book_id).
 */
export const NEXT_MEETING_COLUMNS = "id, club_id, club_book_id, title, starts_at, club_book:club_books!inner(book_id)";

/** A book put forward in a vote, wearing your cover when you have it, with who nominated it. */
export const NOMINATION_COLUMNS = `id, book_id, nominated_by, from_overlap, pitch, book:books!inner(${BOOK_FIELDS}, ${SHOWN_COVER}), nominator:profiles!round_nominations_nominated_by_fkey(username, display_name)`;

/** A meeting, with who is coming and the book it is about. */
export const MEETING_COLUMNS =
  "id, club_id, club_book_id, title, starts_at, ends_at, timezone, location, video_url, notes, updated_at, rsvps:meeting_rsvps(user_id, response, profile:profiles(username, display_name, avatar_url)), club_book:club_books(book:books(id, title))";

/** A comment in a club's discussion of a book, with its reactions. */
export const COMMENT_COLUMNS =
  "id, parent_id, passage_id, author_id, body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, hidden_at, author:profiles!comments_author_id_fkey(display_name, username, avatar_url), reactions:comment_reactions(kind, user_id)";

/** A round of voting on a club's next book. */
export const ROUND_COLUMNS = "id, club_id, title, status, nominations_per_member, winner_book_id, created_at, closed_at";

/** The Vote tile's read of the open round: its step, your ballot (the database shows you no other) and, narrowed to yours by the query, the nominations. */
export const ROUND_TURN_COLUMNS = "status, ballots:round_ballots(user_id), nominations:round_nominations(from_overlap)";

/** What the club's last vote picked, and how many books were in it: the winner on the club page while it waits. */
export const ROUND_PICK_COLUMNS = "winner_book_id, nominations:round_nominations(id)";

/** A round that is open for votes, with its club's name: the nudge in Discover. */
export const OPEN_ROUND_COLUMNS = "id, club_id, title, club:clubs!inner(name)";

/** A poll, with its choices and votes. */
export const POLL_COLUMNS =
  "id, question, allow_multiple, closes_at, closed_at, created_by, created_at, creator:profiles!polls_created_by_fkey(username, display_name), options:poll_options(id, label, position), votes:poll_votes(option_id, user_id)";

/** A report a club's admins review. */
export const REPORT_COLUMNS = "id, subject_type, subject_id, reason, details, status, created_at, reporter:profiles!reports_reporter_id_fkey(display_name)";

/** A reported comment, as the admins see it. */
export const REPORTED_COMMENT_COLUMNS =
  "id, club_book_id, parent_id, author_id, body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, hidden_at, author:profiles!comments_author_id_fkey(display_name, username, avatar_url)";
