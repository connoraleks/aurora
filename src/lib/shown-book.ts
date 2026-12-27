/**
 * Which cover a book shows. The database answers this, in one place, for the website and
 * the iPhone app (supabase/migrations/20270315000100_shown_book.sql); nothing here or in
 * a page works it out.
 *
 * A book has up to three covers: the catalog's (books.cover_url), the one a reader chose
 * for their copy and the one a club shows. The rule:
 *   1. A book shown as someone's (their shelf, activity, a quote, Top 8) wears their cover.
 *   2. A book shown in a club wears the club's cover.
 *   3. Anything else (a duel, a note, a series, a nomination) wears your own cover when
 *      you have the book, else the catalog's.
 *
 * How to ask:
 *   - From a row that ties a reader or a club to a book (user_books, club_books,
 *     club_library_books, progress_events, reading_presence, quotes, top_books): embed
 *     `book:shown_book(id, title, authors, cover_url)` where you would have written
 *     `book:books(...)`. Rules 1 and 2.
 *   - For a book on its own (`from("books")`, or `book:books(...)` under a row with no
 *     reader or club of its own): select SHOWN_COVER in place of `cover_url`. Rule 3. It
 *     looks your copy up per book, so keep it to a screenful of books.
 *   - In SQL: public.cover_for(book, reader).
 *
 * Reading books.cover_url directly is for the few places that mean the catalog's cover
 * itself (the cover picker, cover repair, lists of books you don't have). Each is named,
 * with its reason, in src/lib/shown-book.test.ts, which fails on any other.
 */
export const SHOWN_COVER = "cover_url:shown_cover";
