import {
  LENDING_COPY,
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
  parseBorrowing,
  parseFreeBooks,
  parseFriendsLending,
  parseMyLending,
  requestLine,
  returnLine,
  waitlistNow,
  type FriendCopy,
} from "./lending";
import { ask, type SharedCases } from "./shared-cases-ask";
import { labelWords, type ShelfLabel } from "./shelf-label";

/** Paper books friends lend each other. Every question holds the rows as the database hands them over. */

const TODAY = "2026-12-26";
const person = (id: string, name: string) => ({ id, username: id, display_name: name, avatar_url: null });
const priya = person("priya", "Priya Nair");
const leo = person("leo", "Leo Park");
const ana = person("ana", "Ana Ruiz");
const book = { id: "b1", title: "The Paper Comet", authors: ["Bea Strand"], cover_url: null };
const at = "2026-12-24T10:00:00Z";

type Raw = Record<string, unknown>;
const mine = (over: Raw = {}): Raw => ({ user_book_id: "c1", book, on: true, remind_days: 28, note: null, kept: false, loan: null, waiting: [], ...over });
const out = (over: Raw = {}): Raw => ({ id: "l1", person: priya, lent_at: at, due_on: "2027-01-09", asked_back: false, percent: 34, ...over });
const asked = (id: string, who: Raw | null = leo, message: string | null = null): Raw => ({ id, person: who, asked_at: at, message });
const held = (over: Raw = {}): Raw => ({
  id: "l2", status: "lent", user_book_id: "c2", owner: priya, book, my_book_id: "b1", asked_at: at, due_on: "2027-01-09", asked_back: false, ask_back_note: null, note: null, place: null, out: true, ...over,
});
const copy = (over: Raw = {}): Raw => ({
  user_book_id: "c3", owner: leo, book: { ...book, comic: false }, state: "home", remind_days: 28, due_on: null, with_me: false, holder: null, percent: null, waiting: [], my_request: null, not_now: false, ...over,
});
const wait = (me: boolean, who: Raw | null = null): Raw => ({ person: who, me, asked_at: at });

const DUES = [null, "2026-12-20", "2026-12-25", TODAY, "2026-12-29", "2026-12-30", "2027-01-02", "2027-01-03", "2027-06-23", "2027-06-24", "2028-01-01"];
const PERCENTS = [null, 0, 0.4, 34.9, 99.9, 100];

const MINE: Raw[] = [
  mine(), mine({ on: false }), mine({ kept: true }), mine({ kept: true, waiting: [asked("r1")] }),
  mine({ waiting: [asked("r1")] }), mine({ waiting: [asked("r1", null)] }), mine({ waiting: [asked("r1"), asked("r2", ana)] }),
  mine({ loan: out(), waiting: [asked("r1")] }), mine({ on: false, loan: out({ person: null, percent: null }) }),
  ...PERCENTS.flatMap((percent) => [null, "2026-12-20", TODAY, "2027-01-09"].map((due_on) => mine({ loan: out({ percent, due_on }) }))),
];

const BORROWED: Raw[] = [null, "Signed"].flatMap((note) => [
  ...DUES.map((due_on) => held({ due_on, note })),
  held({ owner: null, note }), held({ asked_back: true, note }), held({ asked_back: true, ask_back_note: "No rush", note }), held({ status: "asked", due_on: null, note }),
]);

const LISTS = [[], [wait(false, ana)], [wait(true)], [wait(false), wait(true), wait(false, ana)]];
const COPIES: Raw[] = [
  ...["home", "out", "kept"].flatMap((state) => LISTS.flatMap((waiting) => [false, true].map((not_now) => copy({ state, waiting, not_now, my_request: waiting.some((w) => w.me) ? "r" : null })))),
  ...PERCENTS.flatMap((percent) => [null, "2026-12-20", TODAY, "2027-01-06"].flatMap((due_on) => [priya, null].map((holder) => copy({ state: "out", holder, percent, due_on })))),
  ...["home", "kept"].map((state) => copy({ state, owner: person("ines", "Ines Duarte") })),   copy({ state: "out", with_me: true, due_on: "2027-01-09" }), copy({ state: "out", with_me: true }), copy({ remind_days: null }),
];

const broken: unknown[] = [null, "x", 7, [], {}];
const RAW = {
  mine: [
    mine(), mine({ book: { id: "b2", title: "No Cover", authors: null } }), mine({ book: { title: "No id" } }), mine({ user_book_id: null }), mine({ note: "", remind_days: null }),
    mine({ loan: out({ person: { id: "x", username: "x_reads" }, due_on: "2027-01-09T00:00:00Z", percent: null }) }), mine({ loan: {} }), mine({ waiting: "x" }), mine({ waiting: [{ person: leo }, asked("r1", { id: "no" }, "")] }), ...broken,
  ],
  borrowed: [held(), held({ status: "returned" }), held({ owner: null, my_book_id: null, note: "" }), held({ user_book_id: "" }), held({ id: null }), held({ due_on: "soon" }), ...broken],
  copies: [copy(), copy({ owner: null }), copy({ state: "weird" }), copy({ percent: 34.25, holder: priya, state: "out" }), copy({ waiting: [wait(true), null, {}] }), copy({ my_request: "" }), ...broken],
  free: [{ ...book, ebook: true, audiobook: true, mine: true }, { ...book, ebook: false, audiobook: true }, book, { title: "No id" }, ...broken],
};

const label = (l: ShelfLabel) => ({ title: l.title, percent: l.second.kind === "progress" ? l.second.percent : null, who: l.who?.display_name ?? null, words: labelWords(l) });
const ids = (all: readonly FriendCopy[]) => all.map((c) => c.user_book_id);
const at4 = (id: string, over: Raw = {}) => copy({ user_book_id: id, ...over });
const SHELF = [
  at4("b", { state: "out", owner: ana }), at4("a"), at4("c", { state: "out", my_request: "r" }), at4("d", { state: "out", with_me: true }), at4("e", { my_request: "r" }), at4("f", { state: "kept", owner: person("zoe", "zoe") }), at4("g", { state: "kept", my_request: "r" }),
];
const ENTRIES = [{ id: "c1", book_id: "b9" }, { id: "c4", book_id: "b4" }, { id: "e1", book_id: "b1" }, { id: "e5", book_id: "b5" }];
const OWN = [
  { lending: [], borrowing: [] },
  { lending: [mine({ user_book_id: "gone" })], borrowing: [held({ status: "asked" }), held({ my_book_id: null }), held({ my_book_id: "b0" })] },
  { lending: [mine({ loan: out() }), mine({ user_book_id: "c4" })], borrowing: [held()] },
  { lending: [mine()], borrowing: [] },
  { lending: [mine({ user_book_id: "e1" })], borrowing: [held(), held({ id: "l5", my_book_id: "b5", owner: ana })] },
];
const WAITING = [
  {
    lending: [
      mine({ waiting: [asked("r1"), asked("r2", ana)] }), mine({ loan: out(), waiting: [asked("r3")] }), mine({ kept: true, waiting: [asked("r4")] }), mine({ on: false, waiting: [asked("r5")] }), mine(),
      mine({ waiting: [asked("r6", null, "Please")] }), mine({ waiting: [asked("r7"), asked("r8"), asked("r9")] }),
    ],
    borrowing: [...DUES.map((due_on, i) => held({ id: `due${i}`, due_on })), held({ id: "back", asked_back: true, due_on: null }), held({ id: "asked", status: "asked", asked_back: true })],
  },
  { lending: [], borrowing: [] },
];
const ENTRY = { id: "c1", book_id: "b1", status: "finished", format: "physical" as string | null };
const MENUS = [
  ...["want_to_read", "reading", "finished", "did_not_finish"].flatMap((status) => [null, "physical", "ebook", "audiobook"].map((format) => ({ ...ENTRY, status, format }))),
].flatMap((entry) => [
  { entry, lending: [] as Raw[], borrowing: [] as Raw[] }, { entry, lending: [mine()], borrowing: [] }, { entry, lending: [], borrowing: [held()] }, { entry, lending: [mine()], borrowing: [held()] },
  { entry, lending: [mine({ user_book_id: "other" })], borrowing: [held({ status: "asked" })] }, { entry, lending: [mine({ on: false, loan: out() })], borrowing: [held({ my_book_id: "b2" })] }, { entry, lending: [mine({ on: false })], borrowing: [] },
]);

const LENDING = "src/domain/lending.ts";
const one = { mine: (raw: Raw) => parseMyLending([raw])[0], held: (raw: Raw) => parseBorrowing([raw])[0], copy: (raw: Raw) => parseFriendsLending([raw])[0] };
const dated = (rows: readonly Raw[]) => rows.map((row) => ({ row, today: TODAY }));
const { promise, privateBook, hiddenLibrary, paperOnly, free, emptyTitle, saidNotNow, lentNow, lentHidden } = LENDING_COPY;

export const LENDING_CASES: Record<string, SharedCases> = {
  "loan-words": ask(LENDING, ["fixed"], () => ({ promise, privateBook, hiddenLibrary, paperOnly, free, emptyTitle, saidNotNow, lentNow, lentHidden })),
  "loan-rows-mine": ask(LENDING, [RAW.mine, {}, null], (rows) =>
    parseMyLending(rows).map((c) => ({ copy: c.user_book_id, title: c.book.title, on: c.on, remind: c.remind_days, note: c.note, kept: c.kept, loan: c.loan && [c.loan.id, c.loan.person?.display_name ?? null, c.loan.due_on, String(c.loan.asked_back)], waiting: c.waiting.map((w) => [w.id, w.person?.display_name ?? null, w.message]) })),
  ),
  "loan-rows-borrowed": ask(LENDING, [RAW.borrowed, {}], (rows) => parseBorrowing(rows).map((b) => [b.id, String(b.status === "lent"), b.user_book_id, b.owner?.display_name ?? null, b.my_book_id, b.due_on, b.note])),
  "loan-rows-friends": ask(LENDING, [RAW.copies, {}], (rows) =>
    parseFriendsLending(rows).map((c) => [c.user_book_id, c.owner.display_name, c.state, c.holder?.display_name ?? null, c.percent == null ? null : c.percent.toFixed(2), c.my_request, c.waiting.map((w) => String(w.me)).join(" ")]),
  ),
  "loan-rows-free": ask(LENDING, [RAW.free, {}], (rows) => parseFreeBooks(rows).map((b) => [b.id, freeFormats(b)])),
  "loan-days": ask(LENDING, DUES.flatMap((day) => (day ? [TODAY, "2027-01-02"].map((today) => ({ day, today })) : [])), ({ day, today }) => loanDay(day, today)),
  "loan-times": ask(LENDING, [14, 28, null], lendingTime),
  "loan-dues": ask(LENDING, DUES.map((day) => ({ day, today: TODAY })), ({ day, today }) => dueLine(day, today)),
  "loan-holders": ask(LENDING, PERCENTS.flatMap((percent) => ["Priya Nair", null].map((name) => ({ name, percent }))), ({ name, percent }) => holderLine(name ? person("x", name) : null, percent)),
  "loan-row-values": ask(LENDING, [null, ...MINE], (row) => lendRowValue(row && one.mine(row))),
  "loan-menus": ask(LENDING, MENUS, ({ entry, lending, borrowing }) => lendMenu({ ...entry, bookId: entry.book_id }, parseMyLending(lending), parseBorrowing(borrowing))),
  "loan-borrowed-lines": ask(LENDING, dated(BORROWED), ({ row, today }) => borrowedLine(one.held(row), today)),
  "loan-more-time": ask(LENDING, dated(BORROWED), ({ row, today }) => canHaveMoreTime(one.held(row), today)),
  "loan-return-lines": ask(LENDING, dated(BORROWED), ({ row, today }) => returnLine(one.held(row), today)),
  "loan-offers": ask(LENDING, dated(COPIES), ({ row, today }) => borrowOffer(one.copy(row), today)),
  "loan-nows": ask(LENDING, dated(COPIES), ({ row, today }) => {
    const now = waitlistNow(one.copy(row), today);
    return now && { who: now.person?.display_name ?? null, title: now.title, detail: now.detail };
  }),
  "loan-labels-friends": ask(LENDING, dated(COPIES), ({ row, today }) => label(friendCopyLabel(one.copy(row), today))),
  "loan-labels-mine": ask(LENDING, dated(MINE), ({ row, today }) => label(myCopyLabel(one.mine(row), today))),
  "loan-labels-borrowed": ask(LENDING, dated(BORROWED), ({ row, today }) => label(borrowedLabel(one.held(row), today))),
  "loan-friend-shelves": ask(LENDING, [SHELF, SHELF.slice(1, 2), SHELF.slice(0, 1), []], (rows) => friendShelves(parseFriendsLending(rows)).map((s) => ({ title: s.title, copies: ids(s.copies) }))),
  "loan-friends": ask(LENDING, [SHELF, []], (rows) => lendingFriends(parseFriendsLending(rows)).map((f) => [f.person.display_name, String(f.count)])),
  "loan-rows-social": ask(LENDING, [[], SHELF, SHELF.slice(0, 1), SHELF.slice(4, 5)], (rows) => lendingRowText(parseFriendsLending(rows))),
  "loan-own-shelves": ask(LENDING, OWN.map((known) => ({ ...known, entries: ENTRIES, today: TODAY })), ({ lending, borrowing, entries, today }) =>
    loanShelves(parseMyLending(lending), parseBorrowing(borrowing), entries.map((e) => ({ id: e.id, book: { id: e.book_id } })), today).map((s) => ({
      name: s.name, groups: s.groups.map((g) => ({ title: g.title, copies: g.entryIds.map((id) => [id, labelWords(s.labels[id])]) })),
    })),
  ),
  "loan-inbox": ask(LENDING, WAITING.map((known) => ({ ...known, today: TODAY })), ({ lending, borrowing, today }) =>
    loanInbox(parseMyLending(lending), parseBorrowing(borrowing), today).map((i) => (i.kind === "request" ? [i.request.id, requestLine(i)] : [i.loan.id, returnLine(i.loan, today)])),
  ),
  "loan-errors": ask(LENDING, [{ message: "loan_out", hint: "Someone has it now. Mark it as back first." }, { message: "loan_not_yours", hint: null }, { message: "duplicate key", hint: "secret" }, { message: "loan_out", hint: "" }], (error) => loanError(error)),
};
