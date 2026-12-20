import { describe, expect, it } from "vitest";
import { buddyStandings, buddySummary, buddyWeekLine, isBuddyHost, friendNoteError, friendsRowValue, parseBuddyRead, parseFriendNote, parseWaitingNote, sentStatus, spotLabel, waitingLine } from "./friend-notes";

const book = { id: "b", title: "Piranesi", authors: ["Susanna Clarke"], cover_url: null };
const sam = { id: "s", username: "sam", display_name: "Sam Lee", avatar_url: null };

describe("friends and books", () => {
  it("parses a note with its people and book", () => {
    const n = parseFriendNote({ id: "n", kind: "spot", percent: "45.00", body: "Wow", created_at: "2026-12-15T10:00:00Z", reached_at: null, outcome: null, author: sam, recipient: null, book });
    expect(n).toMatchObject({ kind: "spot", percent: 45, body: "Wow", author: { display_name: "Sam Lee" }, recipient: null, book: { title: "Piranesi" } });
    expect(parseFriendNote({ id: "n", kind: "poke" })).toBeNull();
  });

  it("parses a waiting note, which never has words", () => {
    const w = parseWaitingNote({ id: "w", created_at: "x", percent: "45.00", book_id: "b", book_title: "Piranesi", book_authors: [], book_cover_url: null, author_id: "s", author_username: "sam", author_display_name: "Sam Lee", author_avatar_url: null });
    expect(w).toMatchObject({ percent: 45, book: { id: "b" }, author: { username: "sam" } });
    expect(w).not.toHaveProperty("body");
    expect(parseWaitingNote({ id: "w" })).toBeNull();
  });

  it("says where a note waits", () => {
    expect(spotLabel(44.6)).toBe("45%");
    expect(spotLabel(0)).toBe("the start");
    expect(waitingLine(100)).toBe("Opens when you finish");
    expect(waitingLine(45)).toBe("Opens when you reach 45%");
  });

  it("tells the sender how a note is doing", () => {
    expect(sentStatus({ kind: "spot", reached_at: null, outcome: null, percent: 45 }, "Sam")).toBe("Waiting for Sam at 45%");
    expect(sentStatus({ kind: "spot", reached_at: "2026-12-15", outcome: null, percent: 45 }, "Sam")).toBe("Sam reached it");
    expect(sentStatus({ kind: "recommend", reached_at: null, outcome: "added", percent: null }, "Sam")).toBe("Sam has it in their library");
    // A dismissed recommendation never tells the sender.
    expect(sentStatus({ kind: "recommend", reached_at: null, outcome: "dismissed", percent: null }, "Sam")).toBe("Sent");
  });

  it("parses and orders a buddy read", () => {
    const read = parseBuddyRead({
      id: "r", created_at: "x", ended: false, my_status: "joined", invited_by: null, book,
      members: [
        { ...sam, id: "me", display_name: "Me", status: "joined", percent: 30 },
        { ...sam, status: "joined", percent: "62.5" },
        { ...sam, id: "a", display_name: "Ana Diaz", status: "invited", percent: null },
        { nope: true },
      ],
    })!;
    expect(read.members).toHaveLength(3);
    expect(buddyStandings(read).map((m) => m.id)).toEqual(["s", "me", "a"]);
    expect(buddySummary(read, "me")).toBe("With Sam and Ana");
    expect(buddySummary({ ...read, my_status: "invited", invited_by: "Sam Lee" }, "me")).toBe("Sam Lee invited you");
    expect(parseBuddyRead({ id: "r", book, my_status: "left" })).toBeNull();
    // Reads from before the schedule columns: no dates, no weeks, everyone a reader.
    expect(read).toMatchObject({ starts_on: null, ends_on: null, weeks: [], my_role: "reader" });
    expect(isBuddyHost(read)).toBe(false);
  });

  it("parses dates, weeks, roles and hidden ratings", () => {
    const read = parseBuddyRead({
      id: "r", ended: false, my_status: "joined", my_role: "cohost", book,
      starts_on: "2027-01-05", ends_on: "2027-01-18",
      weeks: [
        { idx: 0, label: "Chapters 1–9", to_percent: "50.00", starts_on: "2027-01-05", ends_on: "2027-01-11" },
        { idx: 1, label: "Chapters 10–19", to_percent: 100, starts_on: "2027-01-12", ends_on: "2027-01-18" },
        { idx: 2, label: "broken" },
      ],
      members: [
        { ...sam, status: "joined", role: "host", percent: 100, rated: true, rating: null },
        { ...sam, id: "me", status: "joined", role: "cohost", percent: 100, rated: true, rating: 8 },
      ],
    })!;
    expect(read.weeks.map((w) => w.to_percent)).toEqual([50, 100]);
    expect(isBuddyHost(read)).toBe(true);
    expect(read.members[0]).toMatchObject({ role: "host", rated: true, rating: null });
    expect(read.members[1].rating).toBe(8);
    expect(buddyWeekLine(read, "2027-01-13")).toBe("This week: Chapters 10–19");
    expect(buddyWeekLine(read, "2027-01-01")).toBe("Starts Jan 5");
    expect(buddyWeekLine({ ...read, weeks: [] }, "2027-01-10")).toBe("Finish by Jan 18");
    expect(buddyWeekLine(read, "2027-02-01")).toBeNull();
  });

  it("puts the database's refusals into words", () => {
    expect(friendNoteError('new row violates row-level security policy for table "friend_notes"')).toBe("You can only send this to a friend.");
    expect(friendNoteError("duplicate key value violates unique constraint \"friend_notes_one_recommendation\"")).toBe("You've already recommended this book to them.");
    expect(friendNoteError("buddy_read_full")).toBe("A buddy read holds 20 readers. For a bigger group, start a club.");
    expect(friendNoteError("boom")).toBe("That didn't go through. Try again.");
  });
});


describe("friendsRowValue", () => {
  const none = { received: [], sent: [], waiting: [], buddyReads: [] };
  it("leads with waiting notes, then a buddy read, then what came in and went out", () => {
    expect(friendsRowValue(none)).toBe("Recommend or read together");
    expect(friendsRowValue({ ...none, sent: [1, 2] })).toBe("2 sent");
    expect(friendsRowValue({ ...none, sent: [1], received: [1] })).toBe("1 from a friend");
    expect(friendsRowValue({ ...none, received: [1], buddyReads: [1] })).toBe("Buddy read");
    expect(friendsRowValue({ ...none, buddyReads: [1], waiting: [1, 2] })).toBe("2 notes waiting");
  });
});
