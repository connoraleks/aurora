import { describe, expect, it } from "vitest";
import {
  borrowOffer,
  borrowedLabel,
  borrowedLine,
  canHaveMoreTime,
  dueLine,
  freeFormats,
  friendCopyLabel,
  friendShelves,
  holderLine,
  lendMenu,
  lendRowValue,
  lendingFriends,
  lendingRowText,
  lendingTime,
  loanDay,
  loanError,
  loanInbox,
  loanShelves,
  myCopyLabel,
  ordinal,
  parseBorrowing,
  parseFreeBooks,
  parseFriendsLending,
  parseMyLending,
  requestLine,
  returnLine,
  waitlistNow,
  type Borrowing,
  type FriendCopy,
  type MyCopy,
} from "./lending";
import { labelWords } from "./shelf-label";

// The same cases as ios/AuroraTests/LendingTests.swift.
const TODAY = "2026-12-26";
const person = (id: string, name: string) => ({ id, username: id, display_name: name, avatar_url: null });
const priya = person("priya", "Priya Nair");
const leo = person("leo", "Leo Park");
const ana = person("ana", "Ana Ruiz");
const book = { id: "b1", title: "The Paper Comet", authors: ["Bea Strand"], cover_url: null };

const mine = (over: Partial<MyCopy> = {}): MyCopy => ({ user_book_id: "c1", book, on: true, remind_days: 28, note: null, kept: false, loan: null, waiting: [], ...over });
const out = (over: Partial<NonNullable<MyCopy["loan"]>> = {}) => ({ id: "l1", person: priya, lent_at: "2026-12-20T10:00:00Z", due_on: "2027-01-09", asked_back: false, percent: 34 as number | null, ...over });
const asked = (id: string, who = leo, message: string | null = null) => ({ id, person: who, asked_at: "2026-12-24T10:00:00Z", message });
const held = (over: Partial<Borrowing> = {}): Borrowing => ({
  id: "l2", status: "lent", user_book_id: "c2", owner: priya, book, my_book_id: "b1", asked_at: "2026-12-01T10:00:00Z", due_on: "2027-01-09", asked_back: false, ask_back_note: null, note: null, place: null, out: true, ...over,
});
const copy = (over: Partial<FriendCopy> = {}): FriendCopy => ({
  user_book_id: "c3", owner: leo, book, comic: false, state: "home", remind_days: 28, due_on: null, with_me: false, holder: null, percent: null, waiting: [], my_request: null, not_now: false, ...over,
});
const wait = (me: boolean, who: typeof leo | null = null) => ({ person: who, me, asked_at: "2026-12-24T10:00:00Z" });

describe("days and places", () => {
  it("says the day, with the year only when it's far off", () => {
    expect(loanDay("2027-01-09", TODAY)).toBe("Jan 9");
    expect(loanDay("2027-09-09", TODAY)).toBe("Sep 9, 2027");
    expect([1, 2, 3, 4, 11, 12, 13, 21, 102, 113].map(ordinal)).toEqual(["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "102nd", "113th"]);
    expect([dueLine("2027-01-09", TODAY), dueLine("2026-12-20", TODAY), dueLine(null, TODAY)]).toEqual(["Due back Jan 9", "Was due Dec 20", "No return date"]);
    expect([14, 28, null].map(lendingTime)).toEqual(["2 weeks each", "4 weeks each", "No return date"]);
  });
});

describe("your copy", () => {
  it("answers in a word on the book's row", () => {
    expect(lendRowValue(null)).toBe("Off");
    expect(lendRowValue(mine())).toBe("Friends can borrow it");
    expect(lendRowValue(mine({ waiting: [asked("r1")] }))).toBe("Leo asked");
    expect(lendRowValue(mine({ waiting: [asked("r1"), asked("r2", ana)] }))).toBe("2 waiting");
    expect(lendRowValue(mine({ loan: out(), waiting: [asked("r1")] }))).toBe("With Priya");
    expect(lendRowValue(mine({ kept: true, waiting: [asked("r1")] }))).toBe("Yours for now");
  });
  it("says how far along they are only when it may, and never that they haven't started", () => {
    expect([holderLine(priya, 34), holderLine(priya, 100), holderLine(priya, 0), holderLine(priya, null), holderLine(null, null)]).toEqual([
      "Priya is 34% in", "Priya finished it", "Priya has it", "Priya has it", "A friend has it",
    ]);
  });
  it("labels it on your Lending shelf", () => {
    expect(labelWords(myCopyLabel(mine({ loan: out() }), TODAY))).toBe("With Priya, 34%");
    expect(labelWords(myCopyLabel(mine({ loan: out({ percent: null }) }), TODAY))).toBe("Back Jan 9");
    expect(labelWords(myCopyLabel(mine({ loan: out({ percent: null, due_on: null }) }), TODAY))).toBe("With Priya");
    expect(labelWords(myCopyLabel(mine({ waiting: [asked("r1")] }), TODAY))).toBe("1 waiting");
    expect(labelWords(myCopyLabel(mine(), TODAY))).toBe("At home");
    expect(myCopyLabel(mine({ loan: out() }), TODAY).who).toEqual(priya);
  });
});

describe("a book you borrowed", () => {
  it("says whose it is and when it goes back", () => {
    expect(borrowedLine(held({ note: "Signed" }), TODAY)).toEqual({ title: "Borrowed from Priya", detail: "Goes back by Jan 9 · “Signed”" });
    expect(borrowedLine(held({ due_on: null }), TODAY)).toEqual({ title: "Borrowed from Priya", detail: null });
    expect(borrowedLine(held({ due_on: "2026-12-20" }), TODAY).detail).toBe("Was due Dec 20");
    expect(borrowedLine(held({ asked_back: true, ask_back_note: "No rush" }), TODAY)).toEqual({ title: "Priya asked for it back", detail: "“No rush”" });
    expect([held(), held({ due_on: "2026-12-20" }), held({ asked_back: true }), held({ due_on: null })].map((l) => labelWords(borrowedLabel(l, TODAY)))).toEqual(["By Jan 9", "Was due Dec 20", "Asked back", "Priya"]);
  });
  it("offers more time in the last week, unless its owner needs it", () => {
    expect(canHaveMoreTime(held({ due_on: "2027-01-02" }), TODAY)).toBe(true);
    expect(canHaveMoreTime(held({ due_on: "2027-01-03" }), TODAY)).toBe(false);
    expect(canHaveMoreTime(held({ due_on: "2026-12-28", asked_back: true }), TODAY)).toBe(false);
    expect(canHaveMoreTime(held({ due_on: null }), TODAY)).toBe(false);
  });
});

describe("a friend's copy", () => {
  it("offers to ask, to wait, or shows your place", () => {
    expect(borrowOffer(copy(), TODAY)).toEqual({ title: "Borrow Leo's copy", detail: "At home now", action: "Ask" });
    expect(borrowOffer(copy({ waiting: [wait(false, ana)] }), TODAY)).toEqual({ title: "Borrow Leo's copy", detail: "At home now · 1 waiting", action: "Join waitlist" });
    expect(borrowOffer(copy({ state: "out", holder: priya, percent: 62, due_on: "2027-01-06" }), TODAY)).toEqual({ title: "Borrow Leo's copy", detail: "Priya is 62% in, due back Jan 6", action: "Join waitlist" });
    expect(borrowOffer(copy({ state: "out", due_on: "2026-12-01" }), TODAY).detail).toBe("A friend has it");
    expect(borrowOffer(copy({ state: "kept" }), TODAY).detail).toBe("Leo is keeping it for now");
    expect(borrowOffer(copy({ my_request: "r", waiting: [wait(true)] }), TODAY)).toEqual({ title: "You asked for Leo's copy", detail: "Waiting for Leo to say yes", action: "Open" });
    expect(borrowOffer(copy({ state: "out", my_request: "r", waiting: [wait(false), wait(true)] }), TODAY).detail).toBe("You're 2nd on the waitlist");
    expect(borrowOffer(copy({ not_now: true }), TODAY).action).toBe("See");
    expect(borrowOffer(copy({ state: "out", with_me: true, due_on: "2027-01-09" }), TODAY)).toEqual({ title: "You have Leo's copy", detail: "Due back Jan 9", action: "Open" });
  });
  it("says who has it at the top of the waitlist", () => {
    expect(waitlistNow(copy(), TODAY)).toBeNull();
    expect(waitlistNow(copy({ state: "out", holder: priya, percent: 62, due_on: "2027-01-06" }), TODAY)).toEqual({ person: priya, title: "Priya has it now", detail: "62% in, due back Jan 6" });
    expect(waitlistNow(copy({ state: "out", due_on: "2027-01-06" }), TODAY)).toEqual({ person: null, title: "A friend has it now", detail: "Due back Jan 6" });
    expect(waitlistNow(copy({ state: "kept" }), TODAY)?.title).toBe("Leo has it now");
  });
  it("labels it by whose it is, then by who has it", () => {
    const say = (c: FriendCopy) => [labelWords(friendCopyLabel(c, TODAY)), friendCopyLabel(c, TODAY).who?.display_name ?? null];
    expect(say(copy())).toEqual(["Leo", "Leo Park"]);
    expect(say(copy({ state: "out", holder: priya }))).toEqual(["With Priya", "Priya Nair"]);
    expect(say(copy({ state: "out", due_on: "2027-01-06" }))).toEqual(["Back Jan 6", null]);
    expect(say(copy({ state: "out" }))).toEqual(["Lent out", null]);
    expect(say(copy({ state: "kept" }))).toEqual(["With Leo", "Leo Park"]);
    expect(say(copy({ my_request: "r", waiting: [wait(true)] }))).toEqual(["You asked", "Leo Park"]);
    expect(say(copy({ state: "out", my_request: "r", waiting: [wait(false), wait(true)] }))).toEqual(["You're 2nd", "Leo Park"]);
    expect(say(copy({ state: "out", with_me: true }))).toEqual(["With you", null]);
  });
  it("puts what you can ask for first, then what you have and wait for", () => {
    const a = copy({ user_book_id: "a" }), b = copy({ user_book_id: "b", state: "out" }), c = copy({ user_book_id: "c", state: "out", my_request: "r" }), d = copy({ user_book_id: "d", state: "out", with_me: true });
    expect(friendShelves([b, a, c, d]).map((s) => [s.title, s.copies.map((x) => x.user_book_id)])).toEqual([["Ask to borrow", ["a"]], ["Lent out", ["d", "c", "b"]]]);
    expect(friendShelves([])).toEqual([]);
    expect(lendingFriends([copy(), copy({ owner: ana }), copy()]).map((f) => [f.person.username, f.count])).toEqual([["ana", 1], ["leo", 2]]);
    expect([lendingRowText([]), lendingRowText([a, b]), lendingRowText([b])].map((r) => r.detail)).toEqual(["Borrow paper books and comics", "1 you can borrow now", "1 lent out, with a waitlist"]);
  });
});

describe("the Library's own shelves", () => {
  const entries = [{ id: "c1", book: { id: "b9" } }, { id: "c4", book: { id: "b4" } }, { id: "e1", book: { id: "b1" } }];
  it("shows Lending and Borrowed only while they hold something", () => {
    expect(loanShelves([], [], entries, TODAY)).toEqual([]);
    expect(loanShelves([mine({ user_book_id: "gone" })], [held({ status: "asked" })], entries, TODAY)).toEqual([]);
    const [lending, borrowed] = loanShelves([mine({ loan: out() }), mine({ user_book_id: "c4" })], [held()], entries, TODAY);
    expect(lending.groups).toEqual([{ key: "loan-out", title: "With friends", entryIds: ["c1"] }, { key: "loan-home", title: "At home", entryIds: ["c4"] }]);
    expect(borrowed.groups).toEqual([{ key: "loan-with-me", title: "From friends", entryIds: ["e1"] }]);
    expect(labelWords(borrowed.labels.e1)).toBe("By Jan 9");
  });
});

describe("Social's For you", () => {
  it("asks about the first request for a book that's home, and brings up books that go back soon", () => {
    const items = loanInbox(
      [mine({ waiting: [asked("r1"), asked("r2", ana)] }), mine({ loan: out(), waiting: [asked("r3")] }), mine({ kept: true, waiting: [asked("r4")] })],
      [held({ id: "far" }), held({ id: "soon", due_on: "2026-12-29" }), held({ id: "back", asked_back: true }), held({ id: "asked", status: "asked", due_on: null })],
      TODAY,
    );
    expect(items.map((i) => (i.kind === "request" ? i.request.id : i.loan.id))).toEqual(["r1", "soon", "back"]);
    expect(items[0].kind === "request" && requestLine(items[0])).toBe("Leo would like to borrow it, and 1 more waiting");
    expect([held({ due_on: "2026-12-29" }), held({ due_on: "2026-12-20" }), held({ asked_back: true })].map((l) => returnLine(l, TODAY))).toEqual([
      "Goes back to Priya by Dec 29", "Was due back to Priya Dec 20", "Priya asked for it back",
    ]);
  });
});

describe("reading what the database hands over", () => {
  it("keeps what it knows and drops what it can't draw", () => {
    const raw = { user_book_id: "c1", book: { ...book, comic: true }, owner: priya, state: "weird", waiting: [{ person: null, me: true, asked_at: "2026-12-24T10:00:00Z" }], percent: "34.00", due_on: "2027-01-09" };
    expect(parseFriendsLending([raw, { ...raw, owner: null }, null])).toMatchObject([{ comic: true, state: "home", percent: 34, due_on: "2027-01-09", waiting: [{ me: true, person: null }] }]);
    expect(parseMyLending([{ user_book_id: "c1", book, on: true, loan: { id: "l1", person: null, percent: null }, waiting: "x" }])).toMatchObject([{ on: true, kept: false, loan: { id: "l1", person: null, percent: null }, waiting: [] }]);
    expect(parseBorrowing([{ id: "l", user_book_id: "c", status: "lent", book, out: true }, { id: "l", user_book_id: "c", status: "returned", book }])).toHaveLength(1);
    expect([parseMyLending(null), parseBorrowing({}), parseFriendsLending(undefined), parseFreeBooks("x")]).toEqual([[], [], [], []]);
    expect(parseFreeBooks([{ ...book, ebook: true, audiobook: true, mine: false }]).map(freeFormats)).toEqual(["Ebook and audiobook"]);
  });
  it("says the database's own reason, and nothing technical", () => {
    expect(loanError({ message: "loan_out", hint: "Someone has it now. Mark it as back first." })).toBe("Someone has it now. Mark it as back first.");
    expect(loanError({ message: "loan_not_yours", hint: null })).toBe("That didn't go through. Try again.");
    expect(loanError({ message: "duplicate key", hint: "secret" })).toBe("That didn't go through. Try again.");
  });
});

describe("the menu behind a book", () => {
  const entry = { id: "c1", bookId: "b1", status: "finished", format: "physical" };
  it("lends it, or says how it's lent", () => {
    expect(lendMenu(entry, [], [])).toEqual({ on: false, value: "Off" });
    expect(lendMenu(entry, [mine({ waiting: [asked("r1")] })], [])).toEqual({ on: true, value: "Leo asked" });
    expect(lendMenu(entry, [mine({ on: false, loan: out() })], [])).toEqual({ on: true, value: "With Priya" });
  });
  it("doesn't offer to lend on a friend's copy, only your own of the same book", () => {
    expect(lendMenu(entry, [], [held()])).toBeNull();
    expect(lendMenu(entry, [], [held({ status: "asked" })])).toEqual({ on: false, value: "Off" });
    expect(lendMenu(entry, [mine()], [held()])?.on).toBe(true);
  });
  it("is only for a paper copy you have, or one already on the lending shelf", () => {
    for (const other of [{ status: "want_to_read" }, { format: "ebook" }, { format: "audiobook" }]) {
      expect(lendMenu({ ...entry, ...other }, [], [])).toBeNull();
      expect(lendMenu({ ...entry, ...other }, [mine()], [])?.on).toBe(true);
    }
    for (const other of [{ status: "reading" }, { status: "did_not_finish" }, { format: null }]) {
      expect(lendMenu({ ...entry, ...other }, [], [])).toEqual({ on: false, value: "Off" });
    }
  });
});
