import { describe, expect, it } from "vitest";
import {
  addMissingLabel,
  addedMissingText,
  copiedFromText,
  libraryAudience,
  parseSharedShelf,
  parseSharedShelves,
  shareShelfError,
  sharedStatusText,
  shelfFacts,
  shelfFeedFacts,
  shelfIdFromPath,
  shelfMark,
  shelfMessage,
  shelfMoreCovers,
  shelfPath,
  shelfProgressText,
  shelfReplyError,
  suggestionError,
} from "./shelves";

const priya = { id: "priya", username: "priya", display_name: "Priya Shah", avatar_url: null };
const book = (id: string) => ({ id, title: `Book ${id}`, authors: ["Somebody"], cover_url: null });
const row = {
  id: "s1",
  name: "Cozy fantasy for beginners",
  description: "Start here.",
  numbered: true,
  visibility: "link",
  shared_at: "2026-12-27T15:00:00Z",
  owner: priya,
  count: 12,
  my_read: 7,
  missing: 4,
  books: [
    { book: book("b1"), note: "The one everyone means.", mine: { status: "finished", percent: 100 } },
    { book: book("b2"), suggested_by: { id: "sam", username: "sam", display_name: "Sam", avatar_url: null } },
    { book: null },
  ],
  viewer: "friend",
  cheers: [{ emoji: "clap", from_user: "jo" }],
  reply_count: 2,
  last_reply: { author_id: "sam", author_name: "Sam", body: "No Goblin Emperor?", created_at: "2026-12-27T16:00:00Z" },
  can_answer: true,
};

describe("parseSharedShelf", () => {
  it("reads a shelf, and leaves out a row with no book", () => {
    const shelf = parseSharedShelf(row)!;
    expect(shelf.name).toBe("Cozy fantasy for beginners");
    expect(shelf.books.map((b) => b.book.id)).toEqual(["b1", "b2"]);
    expect(shelf.books[0]).toMatchObject({ entry_id: null, note: "The one everyone means.", suggested_by: null, mine: { status: "finished", percent: 100 } });
    expect(shelf.books[1]).toMatchObject({ note: null, mine: null, suggested_by: { id: "sam" } });
    expect(shelf).toMatchObject({ numbered: true, visibility: "link", count: 12, my_read: 7, missing: 4, can_answer: true, replies: [], suggestions: [], copies: null, copied_from: null });
  });

  it("fills in what somebody with only the link isn't told", () => {
    const shelf = parseSharedShelf({ id: "s1", name: "Cozy", owner: priya, viewer: "guest", books: [{ book: book("b1") }] })!;
    expect(shelf).toMatchObject({ shared_at: null, my_read: null, missing: null, count: 1, cheers: [], reply_count: 0, last_reply: null, can_answer: false, visibility: "library", numbered: false });
  });

  it("is null for anything that isn't a shelf", () => {
    expect(parseSharedShelf(null)).toBeNull();
    expect(parseSharedShelf({ id: "s1", name: "Cozy", viewer: "friend" })).toBeNull();
    expect(parseSharedShelf({ ...row, viewer: "somebody" })).toBeNull();
    expect(parseSharedShelves([row, null, { id: "x" }]).map((s) => s.id)).toEqual(["s1"]);
    expect(parseSharedShelves(null)).toEqual([]);
  });

  it("keeps where a copy came from, even once that shelf is closed", () => {
    expect(parseSharedShelf({ ...row, copied_from: { owner: priya, shelf: null } })!.copied_from).toEqual({ owner: priya, shelf: null });
    expect(copiedFromText({ owner: priya, shelf: null })).toBe("Saved from Priya's shelf");
    expect(copiedFromText({ owner: null, shelf: null })).toBe("Saved from a friend's shelf");
  });
});

describe("a shelf's address", () => {
  const id = "0b9d6f0e-3c1a-4d2b-9e7f-1a2b3c4d5e6f";
  it("is the same everywhere, and read back from a path", () => {
    expect(shelfPath(id)).toBe(`/shelves/${id}`);
    expect(shelfIdFromPath(`/shelves/${id}`)).toBe(id);
    expect(shelfIdFromPath(`/shelves/${id.toUpperCase()}/`)).toBe(id);
    expect(shelfIdFromPath("/shelves/not-an-id")).toBeNull();
    expect(shelfIdFromPath(`/shelf/${id}`)).toBeNull();
    expect(shelfIdFromPath(`/shelves/${id}/more`)).toBeNull();
  });
});

describe("what a shelf says", () => {
  it("counts its books and says when they're numbered", () => {
    expect(shelfFacts({ count: 12, numbered: true })).toBe("12 books · numbered");
    expect(shelfFacts({ count: 1, numbered: false })).toBe("1 book");
  });

  it("says how many you've read", () => {
    expect(shelfProgressText({ count: 12, my_read: 7 })).toBe("You've read 7 of 12");
    expect(shelfProgressText({ count: 12, my_read: 12 })).toBe("You've read all 12");
    expect(shelfProgressText({ count: 1, my_read: 1 })).toBe("You've read it");
    expect(shelfProgressText({ count: 12, my_read: 0 })).toBe("You've read 0 of 12");
    expect(shelfProgressText({ count: 12, my_read: null })).toBeNull();
    expect(shelfProgressText({ count: 0, my_read: 0 })).toBeNull();
    expect(shelfFeedFacts({ count: 12, my_read: 7 })).toBe("12 books · you've read 7");
    expect(shelfFeedFacts({ count: 12, my_read: 12 })).toBe("12 books · you've read them all");
    expect(shelfFeedFacts({ count: 12, my_read: 0 })).toBe("12 books");
  });

  it("counts the covers that don't fit", () => {
    const five = [1, 2, 3, 4, 5].map((n) => ({ entry_id: null, book: book(`b${n}`), note: null, suggested_by: null, mine: null }));
    expect(shelfMoreCovers({ count: 12, books: five })).toBe("+7");
    expect(shelfMoreCovers({ count: 5, books: five })).toBeNull();
  });

  it("offers the books you don't have, and says what it added", () => {
    expect(addMissingLabel(4)).toBe("Add 4 to Want to read");
    expect(addMissingLabel(1)).toBe("Add 1 to Want to read");
    expect(addMissingLabel(0)).toBeNull();
    expect(addMissingLabel(null)).toBeNull();
    expect(addedMissingText(4)).toBe("Added 4 books to Want to read.");
    expect(addedMissingText(1)).toBe("Added 1 book to Want to read.");
    expect(addedMissingText(0)).toBe("They're all in your library already.");
  });

  it("marks where each book stands in your own library", () => {
    expect(shelfMark({ status: "finished", percent: 100 })).toBe("Read");
    expect(shelfMark({ status: "reading", percent: 41 })).toBe("Reading, 41%");
    expect(shelfMark({ status: "want_to_read", percent: 0 })).toBe("On your list");
    expect(shelfMark({ status: "did_not_finish", percent: 30 })).toBe("Set aside");
    expect(shelfMark(null)).toBeNull();
  });

  it("names who the library's setting lets in", () => {
    expect(libraryAudience("everyone")).toBe("Everyone on Book Worms");
    expect(libraryAudience("friends_and_clubs")).toBe("Friends and clubmates");
    expect(libraryAudience("friends")).toBe("Friends");
    expect(libraryAudience("only_me")).toBe("Only me");
    expect(libraryAudience(null)).toBe("Friends and clubmates");
  });

  it("sums up a shared shelf for its owner", () => {
    const day = () => "Dec 27";
    const cheers = [1, 2, 3, 4].map((n) => ({ emoji: "clap", from_user: `u${n}` }));
    expect(sharedStatusText({ shared_at: null, cheers, reply_count: 2, copies: null }, day)).toBeNull();
    expect(sharedStatusText({ shared_at: "2026-12-27T15:00:00Z", cheers, reply_count: 2, copies: { count: 1, latest_name: "Maya Lopez" } }, day)).toBe("Shared Dec 27. 4 cheers, 2 replies, and Maya saved a copy.");
    expect(sharedStatusText({ shared_at: "2026-12-27T15:00:00Z", cheers: [], reply_count: 1, copies: { count: 3, latest_name: "Maya" } }, day)).toBe("Shared Dec 27. 1 reply, and 3 friends saved a copy.");
    expect(sharedStatusText({ shared_at: "2026-12-27T15:00:00Z", cheers: cheers.slice(0, 1), reply_count: 0, copies: { count: 0, latest_name: null } }, day)).toBe("Shared Dec 27. 1 cheer.");
    expect(sharedStatusText({ shared_at: "2026-12-27T15:00:00Z", cheers: [], reply_count: 0, copies: null }, day)).toBe("Shared Dec 27.");
  });

  it("writes the message a shelf goes to one friend with", () => {
    expect(shelfMessage("Cozy fantasy", "https://bookworms.live/shelves/s1")).toBe('My shelf "Cozy fantasy": https://bookworms.live/shelves/s1');
  });
});

describe("what went wrong, in words", () => {
  it("for sharing", () => {
    expect(shareShelfError("shelf_empty")).toBe("Put a book on the shelf first. A private book doesn't count.");
    expect(shareShelfError("shelf_private")).toBe("A shelf only you can see can't be shared. Change who can see it first.");
    expect(shareShelfError(undefined)).toBe("Couldn't share the shelf. Try again.");
  });

  it("for a reply", () => {
    expect(shelfReplyError("shelf_reply_rate_limit")).toBe("You've written a lot of replies today. Try again tomorrow.");
    expect(shelfReplyError("shelf not found")).toBe("That shelf isn't there anymore.");
    expect(shelfReplyError('violates check constraint "shelf_replies_body_length"')).toBe("Replies can be 1,000 characters at most.");
    expect(shelfReplyError("anything else")).toBe("Couldn't post your reply. Try again.");
  });

  it("for a suggestion", () => {
    expect(suggestionError('duplicate key value violates unique constraint "shelf_suggestions_once"', "Priya")).toBe("You've suggested that one already. Priya decides whether it goes on.");
    expect(suggestionError("shelf_suggestion_on_shelf", "Priya")).toBe("That book is on the shelf already.");
    expect(suggestionError("shelf_suggestion_rate_limit", "Priya")).toBe("You've made a lot of suggestions today. Try again tomorrow.");
    expect(suggestionError("shelf_suggestion_full", "Priya")).toBe("Priya has a lot of suggestions to look at. Try again later.");
    expect(suggestionError("shelf_suggestions_note", "Priya")).toBe("Keep the reason under 280 characters.");
    expect(suggestionError("shelf not found", "Priya")).toBe("That shelf isn't there anymore.");
    expect(suggestionError(undefined, "Priya")).toBe("Couldn't send your suggestion. Try again.");
  });
});
