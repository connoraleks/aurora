import { describe, expect, it } from "vitest";
import {
  booksToBorrow,
  borrowerText,
  canBorrow,
  copiesText,
  myCopiesText,
  explained,
  filesOf,
  lendingLabel,
  theirCopyText,
} from "./book-lending";
import { parseClubFiles, parseOperatorLending, type Borrower, type ClubFile } from "./book-lending-answers";

const later = "2027-01-17T12:00:00Z";
const zone = "America/New_York";
const book = { id: "dune", title: "Dune", authors: ["Frank Herbert"], published_year: null, cover_url: null };
const file = (over: Partial<ClubFile> = {}): ClubFile => ({ id: "f", format: "ebook", copies: 1, free: 1, owner_id: "ana", back_by: null, my_loan: null, loans: null, book, ...over });
const borrower = (recalled = false): Borrower => ({ id: "l", user_id: "leo", name: "Leo", due_at: later, recalled });

// The same cases as ios/AuroraTests/BookLendingTests.swift.
describe("lending book files in a club", () => {
  it("says how many copies are free", () => {
    expect(copiesText({ copies: 1, free: 1, back_by: null }, zone)).toBe("1 copy, free now");
    expect(copiesText({ copies: 3, free: 2, back_by: later }, zone)).toBe("2 of 3 copies free");
    expect(copiesText({ copies: 1, free: 0, back_by: later }, zone)).toBe("Out until Jan 17");
    expect(copiesText({ copies: 2, free: 0, back_by: later }, zone)).toBe("All 2 out until Jan 17");
    expect(copiesText({ copies: 1, free: 0, back_by: null }, zone)).toBe("With its owner");
    expect(myCopiesText({ copies: 1, free: 0, back_by: null }, zone)).toBe("with you while you read it");
    expect(myCopiesText({ copies: 3, free: 2, back_by: later }, zone)).toBe("2 of 3 copies free");
  });

  it("labels it on the shelf: yours first, else whether you can have one", () => {
    const loan = { id: "l", due_at: later, open: true };
    expect(lendingLabel([file()], "me", zone)).toBe("Borrow");
    expect(lendingLabel([file(), file({ free: 0, my_loan: loan })], "me", zone)).toBe("Yours until Jan 17");
    expect(lendingLabel([file({ owner_id: "me", loans: [] })], "me", zone)).toBe("You share this");
    expect(lendingLabel([file({ owner_id: "me", free: 0, loans: [borrower()] })], "me", zone)).toBe("Yours, 1 out");
    expect(lendingLabel([file({ free: 0, back_by: later })], "me", zone)).toBe("Out until Jan 17");
    expect(lendingLabel([file({ free: 0 })], "me", zone)).toBe("With its owner");
    // Yours has nothing to borrow for you, but a clubmate's may.
    expect(canBorrow([file({ owner_id: "me" })], "me")).toBe(false);
    expect(canBorrow([file({ owner_id: "me" }), file()], "me")).toBe(true);
  });

  it("says who has it", () => {
    expect(borrowerText(borrower(), zone)).toBe("Until Jan 17");
    expect(borrowerText(borrower(true), zone)).toBe("Asked back, by Jan 17");
  });

  it("puts the database's refusals in words", () => {
    expect(explained("all_out")).toBe("Someone just took the last copy. Try again when one is back.");
    expect(explained("connection reset")).toBeNull();
  });

  it("says where your loan stands", () => {
    expect(theirCopyText(file(), zone)).toBe("1 copy, free now");
    expect(theirCopyText(file({ my_loan: { id: "l", due_at: later, open: true } }), zone)).toBe("yours until Jan 17");
    expect(theirCopyText(file({ my_loan: { id: "l", due_at: later, open: false } }), zone)).toBe("on its way back");
  });

  it("lists a book once, with the copy you have first", () => {
    const mine = file({ id: "g", format: "audiobook", my_loan: { id: "l", due_at: later, open: true } });
    const emma = file({ id: "h", book: { ...book, id: "emma", title: "Emma" } });
    expect(booksToBorrow([file(), emma, mine]).map((b) => b.title)).toEqual(["Dune", "Emma"]);
    expect(filesOf([file(), emma, mine], "dune").map((f) => f.id)).toEqual(["g", "f"]);
  });

  it("reads the database's answer, and shows nothing for anything else", () => {
    expect(parseClubFiles({ can_lend: true, files: [{ ...file(), shared_at: later }] }).files[0].book.title).toBe("Dune");
    expect(parseClubFiles(null)).toEqual({ canLend: false, files: [] });
    expect(parseOperatorLending({ is_on: true, every_club: true, loans: 2, clubs: [{ id: "c", name: "Thursday", allowed: false }] })?.clubs[0].name).toBe("Thursday");
    expect(parseOperatorLending(null)).toBeNull();
  });
});
