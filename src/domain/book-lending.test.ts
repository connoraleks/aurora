import { describe, expect, it } from "vitest";
import {
  booksToBorrow,
  canBorrow,
  copiesText,
  copyToAskFor,
  explained,
  filesOf,
  lendingLabel,
  myRequestText,
  otherReaders,
  ownersText,
  pausedText,
  readerText,
  requestText,
  sharedCopies,
  sharedText,
  yesMeans,
} from "./book-lending";
import { parseClubFiles, parseOperatorLending, parseSharedBooks, type ClubFile, type FileReader } from "./book-lending-answers";

const later = "2027-01-03T12:00:00Z";
const zone = "America/New_York";
const book = { id: "dune", title: "Dune", authors: ["Frank Herbert"], published_year: null, cover_url: null };
const file = (over: Partial<ClubFile> = {}): ClubFile => ({ id: "f", format: "ebook", free: !over.readers?.length, owner_id: "ana", readers: [], my_request: null, requests: null, book, ...over });
const reader = (over: Partial<FileReader> = {}): FileReader => ({ user_id: "sage", name: "Sage", offline_until: null, wanted: false, ...over });
const me = reader({ user_id: "me", name: "Me" });
/** The copies of one book in one format. */
const all = (...files: ClubFile[]) => sharedCopies(files, "me")[0];
const says = (...files: ClubFile[]) => copiesText(all(...files), "me", zone);

// The same cases as ios/AuroraTests/BookLendingTests.swift.
describe("lending book files in a club", () => {
  it("says how a book stands", () => {
    expect(says(file())).toBe("Free to open");
    expect(says(file({ readers: [reader()] }))).toBe("Sage has this open");
    expect(says(file({ readers: [reader({ offline_until: later })] }))).toBe("Sage has it offline until Jan 3");
    // Everyone who shares it adds a copy.
    expect(says(file({ readers: [reader()] }), file({ owner_id: "leo" }), file({ owner_id: "priya" }))).toBe("2 of 3 copies free");
    expect(says(file({ readers: [reader()] }), file({ owner_id: "leo", readers: [reader({ user_id: "leo" })] }))).toBe("All 2 copies are in use");
    expect(says(file(), file({ owner_id: "leo", readers: [me] }))).toBe("You have this open");
    // Somebody whose reading you may not see has no name here.
    expect(says(file({ readers: [reader({ user_id: null, name: null })] }))).toBe("Someone has this open");
    expect(readerText(reader({ offline_until: later, wanted: true }), "me", zone)).toBe("Sage has it offline until Jan 3, asked back");
  });

  it("says whose copies they are", () => {
    const name = (id: string) => id[0].toUpperCase() + id.slice(1);
    const own = file({ owner_id: "me" });
    expect(ownersText(all(own), name)).toBe("Yours");
    expect(ownersText(all(file()), name)).toBe("From Ana");
    expect(ownersText(all(file(), own), name)).toBe("From you and Ana");
    expect(ownersText(all(...["ana", "leo", "priya", "sage"].map((owner_id) => file({ owner_id }))), name)).toBe("From Ana, Leo and 2 more");
  });

  it("lists the others when one line can't", () => {
    const names = (...files: ClubFile[]) => otherReaders(all(...files), "me").map((r) => r.reader.name);
    expect(names(file({ readers: [reader()] }))).toEqual([]);
    expect(names(file({ readers: [reader()] }), file({ owner_id: "leo", readers: [me] }))).toEqual(["Sage"]);
    expect(names(file({ owner_id: "me", readers: [reader()] }))).toEqual(["Sage"]);
  });

  it("asks one owner for days offline: whoever you asked, else for the copy you have, else a free one", () => {
    const busy = file({ id: "busy", readers: [reader()] });
    const free = file({ id: "free", owner_id: "leo" });
    const open = file({ id: "open", owner_id: "priya", readers: [me] });
    const no = file({ id: "no", owner_id: "sage", my_request: { days: 3, status: "declined" } });
    const asked = file({ id: "asked", owner_id: "ash", readers: [reader()], my_request: { days: 3, status: "asked" } });
    const away = file({ id: "away", readers: [{ ...me, offline_until: later }] });
    const pick = (...files: ClubFile[]) => copyToAskFor(files, "me").id;
    expect(pick(no, busy, free, open, asked, away)).toBe("away");
    expect(pick(no, busy, free, open, asked)).toBe("asked");
    expect(pick(no, busy, free, open)).toBe("open");
    expect(pick(no, busy, free)).toBe("free");
    expect(pick(no, busy)).toBe("busy");
    expect(pick(no)).toBe("no");
  });

  it("labels it on the shelf: yours first, else whether you can open one", () => {
    expect(lendingLabel([file()], "me", zone)).toBe("Borrow");
    expect(lendingLabel([file(), file({ readers: [{ ...me, offline_until: later }] })], "me", zone)).toBe("Yours until Jan 3");
    expect(lendingLabel([file({ owner_id: "me", requests: [] })], "me", zone)).toBe("You share this");
    expect(lendingLabel([file({ owner_id: "me", requests: [{ id: "q", user_id: "leo", name: "Leo", days: 3 }] })], "me", zone)).toBe("1 request");
    expect(lendingLabel([file({ readers: [reader({ offline_until: later })] })], "me", zone)).toBe("Offline until Jan 3");
    expect(lendingLabel([file({ readers: [reader()] })], "me", zone)).toBe("In use");
    // One you share is one you have. A clubmate's audiobook of it is another matter.
    expect(canBorrow([file({ owner_id: "me" }), file()], "me")).toBe(false);
    expect(lendingLabel([file({ owner_id: "me" }), file()], "me", zone)).toBe("You share this");
    expect(canBorrow([file({ owner_id: "me" }), file({ format: "audiobook" })], "me")).toBe(true);
  });

  it("asks for days offline, and says what a yes costs", () => {
    expect(requestText("Leo", 1)).toBe("Leo asks to borrow this for 1 day, offline.");
    expect(yesMeans(1, "Leo")).toBe("If you say yes, you can't open it yourself while Leo has it.");
    expect(yesMeans(2, "Leo")).toBe("If you say yes, your copy is out while Leo has it. You can open it only when somebody else's is free.");
    expect(myRequestText({ days: 3, status: "asked" }, "Ana")).toBe("You asked Ana for 3 days. Waiting for an answer.");
    expect(myRequestText({ days: 3, status: "allowed" }, "Ana")).toBe("Ana said yes to 3 days. They start when you save it in the iPhone app, within a week.");
    expect(myRequestText({ days: 3, status: "declined" }, "Ana")).toBe("Ana said not this time. You can ask again tomorrow.");
  });

  it("lists what you share, and why nobody can open it", () => {
    expect(sharedText({ format: "ebook", clubs: ["Early Birds"] })).toBe("Ebook · Early Birds");
    expect(sharedText({ format: "audiobook", clubs: ["Early Birds", "Night Owls"] })).toBe("Audiobook · Early Birds, Night Owls");
    expect(pausedText(null)).toBeNull();
    expect(pausedText("private")).toBe("Nobody can open it while you keep it private.");
    expect(pausedText("off")).toBe("Borrowing is off right now, so nobody can open it.");
    expect(parseSharedBooks(null)).toEqual([]);
  });

  it("puts the database's refusals in words", () => {
    expect(explained("said_no")).toBe("The answer was not this time. You can ask again tomorrow.");
    expect(explained("connection reset")).toBeNull();
  });

  it("lists a book once, with the format you have first", () => {
    const mine = file({ id: "g", format: "audiobook", readers: [me] });
    const emma = file({ id: "h", book: { ...book, id: "emma", title: "Emma" } });
    expect(booksToBorrow([file(), emma, mine]).map((b) => b.title)).toEqual(["Dune", "Emma"]);
    expect(sharedCopies(filesOf([file(), emma, mine], "dune"), "me").map((c) => c.files.map((f) => f.id))).toEqual([["g"], ["f"]]);
  });

  it("reads the database's answer, and shows nothing for anything else", () => {
    expect(parseClubFiles({ can_lend: true, files: [{ ...file(), shared_at: later }] }).files[0].book.title).toBe("Dune");
    expect(parseClubFiles(null)).toEqual({ canLend: false, files: [] });
    expect(parseOperatorLending({ is_on: true, every_club: true, open: 2, clubs: [{ id: "c", name: "Thursday", allowed: false }] })?.clubs[0].name).toBe("Thursday");
    expect(parseOperatorLending(null)).toBeNull();
  });
});
