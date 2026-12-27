import { describe, expect, it } from "vitest";
import { booksToBorrow, canBorrow, copiesText, explained, filesOf, lendingLabel, myRequestText, otherReaders, pausedText, readerText, requestText, sharedText, yesMeans } from "./book-lending";
import { parseClubFiles, parseOperatorLending, parseSharedBooks, type ClubFile, type FileReader } from "./book-lending-answers";

const later = "2027-01-03T12:00:00Z";
const zone = "America/New_York";
const book = { id: "dune", title: "Dune", authors: ["Frank Herbert"], published_year: null, cover_url: null };
const file = (over: Partial<ClubFile> = {}): ClubFile => ({ id: "f", format: "ebook", copies: 1, free: 1, owner_id: "ana", readers: [], my_request: null, requests: null, book, ...over });
const reader = (over: Partial<FileReader> = {}): FileReader => ({ user_id: "sage", name: "Sage", offline_until: null, wanted: false, ...over });
const me = reader({ user_id: "me", name: "Me" });

// The same cases as ios/AuroraTests/BookLendingTests.swift.
describe("lending book files in a club", () => {
  it("says how a copy stands", () => {
    expect(copiesText(file(), "me", zone)).toBe("Free to open");
    expect(copiesText(file({ copies: 3, free: 2, readers: [reader()] }), "me", zone)).toBe("2 of 3 copies free");
    expect(copiesText(file({ free: 0, readers: [reader()] }), "me", zone)).toBe("Sage has this open");
    expect(copiesText(file({ free: 0, readers: [reader({ offline_until: later })] }), "me", zone)).toBe("Sage has it offline until Jan 3");
    expect(copiesText(file({ copies: 2, free: 0, readers: [reader(), reader({ user_id: "leo" })] }), "me", zone)).toBe("All 2 copies are in use");
    expect(copiesText(file({ copies: 2, free: 1, readers: [me] }), "me", zone)).toBe("You have this open");
    // Somebody whose reading you may not see has no name here.
    expect(copiesText(file({ free: 0, readers: [reader({ user_id: null, name: null })] }), "me", zone)).toBe("Someone has this open");
    expect(readerText(reader({ offline_until: later, wanted: true }), "me", zone)).toBe("Sage has it offline until Jan 3, asked back");
  });

  it("lists the others when one line can't", () => {
    expect(otherReaders(file({ free: 0, readers: [reader()] }), "me")).toEqual([]);
    expect(otherReaders(file({ copies: 2, free: 0, readers: [reader(), me] }), "me")).toEqual([reader()]);
    expect(otherReaders(file({ owner_id: "me", free: 0, readers: [reader()] }), "me")).toEqual([reader()]);
  });

  it("labels it on the shelf: yours first, else whether you can open one", () => {
    expect(lendingLabel([file()], "me", zone)).toBe("Borrow");
    expect(lendingLabel([file(), file({ free: 0, readers: [{ ...me, offline_until: later }] })], "me", zone)).toBe("Yours until Jan 3");
    expect(lendingLabel([file({ owner_id: "me", requests: [] })], "me", zone)).toBe("You share this");
    expect(lendingLabel([file({ owner_id: "me", requests: [{ id: "q", user_id: "leo", name: "Leo", days: 3 }] })], "me", zone)).toBe("1 request");
    expect(lendingLabel([file({ free: 0, readers: [reader({ offline_until: later })] })], "me", zone)).toBe("Offline until Jan 3");
    expect(lendingLabel([file({ free: 0, readers: [reader()] })], "me", zone)).toBe("In use");
    // Yours has nothing to borrow for you, but a clubmate's may.
    expect(canBorrow([file({ owner_id: "me" })], "me")).toBe(false);
    expect(canBorrow([file({ owner_id: "me" }), file()], "me")).toBe(true);
  });

  it("asks for days offline, and says what a yes costs", () => {
    expect(requestText("Leo", 1)).toBe("Leo asks to borrow this for 1 day, offline.");
    expect(yesMeans(1, "Leo")).toBe("If you say yes, you can't open it yourself while Leo has it.");
    expect(yesMeans(2, "Leo")).toContain("that copy is out while Leo has it");
    expect(myRequestText({ days: 3, status: "asked" }, "Ana")).toBe("You asked Ana for 3 days. Waiting for an answer.");
    expect(myRequestText({ days: 3, status: "allowed" }, "Ana")).toBe("Ana said yes to 3 days. They start when you save it in the iPhone app, within a week.");
    expect(myRequestText({ days: 3, status: "declined" }, "Ana")).toBe("Ana said not this time. You can ask again tomorrow.");
  });

  it("lists what you share, and why nobody can open it", () => {
    expect(sharedText({ format: "ebook", copies: 1, clubs: ["Early Birds"] })).toBe("Ebook, 1 copy · Early Birds");
    expect(sharedText({ format: "audiobook", copies: 2, clubs: ["Early Birds", "Night Owls"] })).toBe("Audiobook, 2 copies · Early Birds, Night Owls");
    expect(pausedText(null)).toBeNull();
    expect(pausedText("private")).toBe("Nobody can open it while you keep it private.");
    expect(pausedText("off")).toBe("Borrowing is off right now, so nobody can open it.");
    expect(parseSharedBooks(null)).toEqual([]);
  });

  it("puts the database's refusals in words", () => {
    expect(explained("said_no")).toBe("The answer was not this time. You can ask again tomorrow.");
    expect(explained("connection reset")).toBeNull();
  });

  it("lists a book once, with the copy you have first", () => {
    const mine = file({ id: "g", format: "audiobook", readers: [me] });
    const emma = file({ id: "h", book: { ...book, id: "emma", title: "Emma" } });
    expect(booksToBorrow([file(), emma, mine]).map((b) => b.title)).toEqual(["Dune", "Emma"]);
    expect(filesOf([file(), emma, mine], "dune", "me").map((f) => f.id)).toEqual(["g", "f"]);
  });

  it("reads the database's answer, and shows nothing for anything else", () => {
    expect(parseClubFiles({ can_lend: true, files: [{ ...file(), shared_at: later }] }).files[0].book.title).toBe("Dune");
    expect(parseClubFiles(null)).toEqual({ canLend: false, files: [] });
    expect(parseOperatorLending({ is_on: true, every_club: true, open: 2, clubs: [{ id: "c", name: "Thursday", allowed: false }] })?.clubs[0].name).toBe("Thursday");
    expect(parseOperatorLending(null)).toBeNull();
  });
});
