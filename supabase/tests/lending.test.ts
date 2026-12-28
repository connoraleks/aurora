import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let ben: string; // the owner's friend, and Dee's
let dee: string; // the owner's friend, and Ben's
let far: string; // the owner's friend, a stranger to Ben and Dee
let stranger: string;
let book: string;
let comic: string;
let copy: string;
let comicCopy: string;

interface Person {
  id: string;
  display_name: string;
}
interface Lending {
  user_book_id: string;
  book: { id: string; title: string };
  on: boolean;
  remind_days: number | null;
  note: string | null;
  kept: boolean;
  loan: { id: string; person: Person | null; due_on: string | null; asked_back: boolean; percent: number | null } | null;
  waiting: { id: string; person: Person | null; message: string | null }[];
}
interface Borrowing {
  id: string;
  status: "asked" | "lent";
  owner: Person | null;
  book: { id: string };
  my_book_id: string | null;
  due_on: string | null;
  asked_back: boolean;
  ask_back_note: string | null;
  note: string | null;
  place: number | null;
  out: boolean;
}
interface FriendCopy {
  user_book_id: string;
  owner: Person;
  book: { id: string; title: string; comic: boolean };
  state: "home" | "out" | "kept";
  with_me: boolean;
  holder: Person | null;
  percent: number | null;
  waiting: { person: Person | null; me: boolean }[];
  my_request: string | null;
  not_now: boolean;
}

const lending = async (user: string, bookId: string | null = null) =>
  (await db.as(user, (q) => q<{ r: Lending[] }>("select public.my_lending($1) as r", [bookId])))[0].r;
const borrowing = async (user: string) => (await db.as(user, (q) => q<{ r: Borrowing[] }>("select public.my_borrowing() as r")))[0].r;
const friends = async (user: string, bookId: string | null = null) =>
  (await db.as(user, (q) => q<{ r: FriendCopy[] }>("select public.friends_lending($1) as r", [bookId])))[0].r;

const lend = (user: string, userBook: string, on: boolean, days: number | null = 28, note: string | null = null) =>
  db.as(user, (q) => q("select public.set_lending($1, $2, $3, $4)", [userBook, on, days, note]));
const ask = async (user: string, userBook: string, message: string | null = null) =>
  (await db.as(user, (q) => q<{ id: string }>("select public.ask_to_borrow($1, $2) as id", [userBook, message])))[0].id;
const answer = (user: string, loan: string, yes: boolean) => db.as(user, (q) => q("select public.answer_loan_request($1, $2)", [loan, yes]));
const giveBack = (user: string, loan: string) => db.as(user, (q) => q("select public.return_loan($1)", [loan]));

const bell = (user: string) =>
  db.admin<{ kind: string; data: Record<string, unknown> }>(
    "select kind, data from public.notifications where user_id = $1 and kind like 'loan%' and read_at is null order by created_at",
    [user],
  );
const kinds = async (user: string) => (await bell(user)).map((r) => r.kind);
const remind = async () => (await db.asServer((q) => q<{ n: number }>("select public.queue_loan_reminders() as n")))[0].n;

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("lend-owner@example.com");
  ben = await db.createUser("lend-ben@example.com");
  dee = await db.createUser("lend-dee@example.com");
  far = await db.createUser("lend-far@example.com");
  stranger = await db.createUser("lend-stranger@example.com");
  await db.admin(
    `insert into public.friendships (requester_id, addressee_id, status)
     values ($1, $2, 'accepted'), ($1, $3, 'accepted'), ($1, $4, 'accepted'), ($2, $3, 'accepted')`,
    [owner, ben, dee, far],
  );
  [book] = (await db.admin<{ id: string }>("insert into public.books (title, authors) values ('Piranesi', '{Susanna Clarke}') returning id")).map((r) => r.id);
  [comic] = (await db.admin<{ id: string }>("insert into public.books (title, comic_kind) values ('Saga', 'issue') returning id")).map((r) => r.id);
  [copy, comicCopy] = await db.as(owner, async (q) => {
    const add = async (id: string) =>
      (await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'finished', 'physical') returning id", [id]))[0].id;
    return [await add(book), await add(comic)];
  });
});

afterAll(async () => {
  await db?.close();
});

describe("putting a copy on the lending shelf", () => {
  it("is the owner's call, for their own copy", async () => {
    await expect(lend(ben, copy, true)).rejects.toThrow(/loan_not_yours/);
    await lend(owner, copy, true, 28, "  Signed, please keep the jacket on  ");
    await lend(owner, comicCopy, true, null);
    const mine = await lending(owner);
    expect(mine.map((m) => [m.book.title, m.on, m.remind_days, m.note])).toEqual([
      ["Piranesi", true, 28, "Signed, please keep the jacket on"],
      ["Saga", true, null, null],
    ]);
    expect(await lending(owner, comic)).toHaveLength(1);
  });

  it("takes only the reminder choices the app offers", async () => {
    await expect(lend(owner, copy, true, 3)).rejects.toThrow(/lendable_books_remind/);
  });

  it("shows to friends, comics too, and to nobody else", async () => {
    expect((await friends(ben)).map((f) => [f.book.title, f.book.comic, f.state, f.owner.id])).toEqual([
      ["Piranesi", false, "home", owner],
      ["Saga", true, "home", owner],
    ]);
    expect(await friends(ben, book)).toHaveLength(1);
    expect(await friends(stranger)).toEqual([]);
    expect(await friends(owner)).toEqual([]);
  });

  it("leaves out a clubmate who isn't a friend", async () => {
    const club = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Lenders') as id"))[0].id);
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [club, stranger]);
    expect(await friends(stranger)).toEqual([]);
    await expect(ask(stranger, copy)).rejects.toThrow(/loan_not_lending/);
    await db.admin("delete from public.club_memberships where club_id = $1 and user_id = $2", [club, stranger]);
  });

  it("can't be written past the functions", async () => {
    await expect(db.as(ben, (q) => q("insert into public.lendable_books (user_book_id, user_id) values ($1, $2)", [copy, ben]))).rejects.toThrow(/permission denied/);
    await expect(
      db.as(ben, (q) => q("insert into public.book_loans (user_book_id, owner_id, borrower_id, status) values ($1, $2, $3, 'lent')", [copy, owner, ben])),
    ).rejects.toThrow(/permission denied/);
    expect(await db.as(ben, (q) => q("select * from public.lendable_books"))).toEqual([]);
  });
});

describe("one copy, one reader at a time", () => {
  let first: string;
  let second: string;

  it("asks the owner, once", async () => {
    first = await ask(ben, copy, "  Been meaning to read this  ");
    await expect(ask(ben, copy)).rejects.toThrow(/loan_already_asked/);
    expect(await bell(owner)).toMatchObject([{ kind: "loan_request", data: { book_title: "Piranesi", snippet: "Been meaning to read this" } }]);
    expect((await friends(ben, book))[0].my_request).toBe(first);
    expect(await borrowing(ben)).toMatchObject([{ id: first, status: "asked", place: 1, out: false }]);
  });

  it("is only the owner's to answer", async () => {
    await expect(answer(ben, first, true)).rejects.toThrow(/loan_no_request/);
    await expect(answer(stranger, first, true)).rejects.toThrow(/loan_no_request/);
  });

  it("lends it: a due date, the borrower's library, and the news", async () => {
    await answer(owner, first, true);
    const [loan] = await borrowing(ben);
    expect(loan).toMatchObject({ status: "lent", note: "Signed, please keep the jacket on", my_book_id: book, asked_back: false });
    const [{ days }] = await db.admin<{ days: number }>("select $1::date - current_date as days", [loan.due_on]);
    expect(days).toBe(28);
    expect(await kinds(ben)).toEqual(["loan_lent"]);
    // The request has been dealt with, so it leaves the bell.
    expect(await kinds(owner)).toEqual([]);
    const [entry] = await db.admin<{ status: string; format: string }>("select status, format from public.user_books where user_id = $1 and book_id = $2", [ben, book]);
    expect(entry).toEqual({ status: "want_to_read", format: "physical" });
  });

  it("puts the next friend in line, and won't lend it twice", async () => {
    second = await ask(dee, copy);
    expect((await friends(dee, book))[0]).toMatchObject({ state: "out", waiting: [{ me: true }] });
    expect((await borrowing(dee))[0]).toMatchObject({ place: 1, out: true });
    await expect(answer(owner, second, true)).rejects.toThrow(/loan_out/);
    await expect(
      db.admin("insert into public.book_loans (user_book_id, owner_id, borrower_id, status) values ($1, $2, $3, 'lent')", [copy, owner, far]),
    ).rejects.toThrow(/book_loans_one_holder/);
  });

  it("shows who has it and how far they are only to people who may see that reader", async () => {
    await db.as(ben, (q) => q("update public.user_books set status = 'reading', progress_percent = 40 where book_id = $1", [book]));
    expect((await lending(owner, book))[0].loan).toMatchObject({ person: { id: ben }, percent: 40 });
    expect((await friends(dee, book))[0]).toMatchObject({ holder: { id: ben }, percent: 40 });
    // Far is the owner's friend and doesn't know Ben or Dee.
    expect((await friends(far, book))[0]).toMatchObject({ state: "out", holder: null, percent: null, waiting: [{ person: null, me: false }] });

    // Ben keeps the book private: the owner still knows who has it, and no longer how far.
    await db.as(ben, (q) => q("update public.user_books set private = true where book_id = $1", [book]));
    expect((await lending(owner, book))[0].loan).toMatchObject({ person: { id: ben }, percent: null });
    expect((await friends(dee, book))[0]).toMatchObject({ holder: null, percent: null });
    await db.as(ben, (q) => q("update public.user_books set private = false where book_id = $1", [book]));

    // Or shares their library with nobody.
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [ben]);
    expect((await lending(owner, book))[0].loan).toMatchObject({ person: { id: ben }, percent: null });
    expect((await friends(dee, book))[0]).toMatchObject({ holder: null, percent: null });
    await db.admin("update public.user_settings set shelf_visibility = 'friends' where user_id = $1", [ben]);
  });

  it("comes back, and the owner hears who is next", async () => {
    await expect(giveBack(dee, first)).rejects.toThrow(/loan_not_out/);
    await giveBack(ben, first);
    const [news] = (await bell(owner)).filter((n) => n.kind === "loan_returned");
    const [{ display_name }] = await db.admin<{ display_name: string }>("select display_name from public.profiles where id = $1", [dee]);
    expect(news.data.next_name).toBe(display_name);
    expect(await borrowing(ben)).toEqual([]);
    expect(await kinds(ben)).toEqual([]);
    // Nobody gets it until the owner says so.
    expect((await lending(owner, book))[0]).toMatchObject({ loan: null, waiting: [{ id: second }] });
    await expect(giveBack(owner, first)).rejects.toThrow(/loan_not_out/);
  });

  it("lets someone leave the line", async () => {
    await db.as(ben, (q) => q("select public.cancel_loan_request($1)", [second]));
    expect(await borrowing(dee)).toHaveLength(1);
    await db.as(dee, (q) => q("select public.cancel_loan_request($1)", [second]));
    expect(await borrowing(dee)).toEqual([]);
    expect(await kinds(owner)).not.toContain("loan_request");
  });
});

describe("the owner comes first", () => {
  let loan: string;

  it("can ask for it back any time, once", async () => {
    loan = await ask(ben, copy);
    await answer(owner, loan, true);
    const waiting = await ask(dee, copy);
    await expect(db.as(ben, (q) => q("select public.ask_for_book_back($1)", [loan]))).rejects.toThrow(/loan_not_out/);
    await db.as(owner, (q) => q("select public.ask_for_book_back($1, $2)", [loan, "Rereading it for club"]));
    await expect(db.as(owner, (q) => q("select public.ask_for_book_back($1)", [loan]))).rejects.toThrow(/loan_not_out/);
    expect((await bell(ben)).at(-1)).toMatchObject({ kind: "loan_asked_back", data: { snippet: "Rereading it for club" } });
    expect((await borrowing(ben))[0]).toMatchObject({ asked_back: true, ask_back_note: "Rereading it for club" });
    await expect(db.as(ben, (q) => q("select public.keep_loan_longer($1)", [loan]))).rejects.toThrow(/loan_no_more_time/);
    expect(waiting).toBeTruthy();
  });

  it("then keeps it until they lend it again, with the line still there", async () => {
    await giveBack(ben, loan);
    const [news] = (await bell(owner)).filter((n) => n.kind === "loan_returned").slice(-1);
    expect(news.data.next_name).toBeNull();
    expect((await friends(dee, book))[0]).toMatchObject({ state: "kept", waiting: [{ me: true }] });
    expect((await lending(owner, book))[0]).toMatchObject({ kept: true, loan: null });
    await db.as(ben, (q) => q("select public.ready_to_lend($1)", [copy]));
    expect((await lending(owner, book))[0].kept).toBe(true);
    await db.as(owner, (q) => q("select public.ready_to_lend($1)", [copy]));
    expect((await friends(dee, book))[0].state).toBe("home");
  });

  it("can take back a not now, for a few minutes, and the friend keeps their place in line", async () => {
    const undo = (user: string, loan: string) => db.as(user, (q) => q("select public.undo_loan_not_now($1)", [loan]));
    const [{ id }] = await borrowing(dee);
    const line = (await lending(owner, book))[0].waiting.map((w) => w.id);
    await answer(owner, id, false);
    await expect(undo(dee, id)).rejects.toThrow(/loan_no_request/); // the owner's call
    await undo(owner, id);
    expect((await lending(owner, book))[0].waiting.map((w) => w.id)).toEqual(line);
    await expect(undo(owner, id)).rejects.toThrow(/loan_no_request/); // nothing to take back

    await answer(owner, id, false);
    await db.admin("update public.book_loans set answered_at = now() - interval '11 minutes' where id = $1", [id]);
    await expect(undo(owner, id)).rejects.toThrow(/loan_no_request/);
    await db.admin("update public.book_loans set status = 'asked', answered_at = null where id = $1", [id]);
  });

  it("can say not now, quietly", async () => {
    const [{ id }] = await borrowing(dee);
    const before = await kinds(dee);
    await answer(owner, id, false);
    expect(await kinds(dee)).toEqual(before);
    expect(await borrowing(dee)).toEqual([]);
    expect((await friends(dee, book))[0]).toMatchObject({ not_now: true, my_request: null });
    await expect(ask(dee, copy)).rejects.toThrow(/loan_not_now/);
    await db.admin("update public.book_loans set answered_at = now() - interval '15 days' where id = $1", [id]);
    expect((await friends(dee, book))[0].not_now).toBe(false);
    await db.as(dee, (q) => q("select public.cancel_loan_request(public.ask_to_borrow($1, null))", [copy]));
  });
});

describe("reminders", () => {
  let loan: string;

  it("remind the borrower once, two days before", async () => {
    await db.admin("delete from app.notify_log");
    loan = await ask(ben, copy);
    await answer(owner, loan, true);
    expect(await remind()).toBe(0);
    await db.admin("update public.book_loans set due_on = current_date + 2 where id = $1", [loan]);
    expect(await remind()).toBe(1);
    expect(await remind()).toBe(0);
    expect((await kinds(ben)).at(-1)).toBe("loan_due");
  });

  it("let the borrower keep it two more weeks, and tell the owner", async () => {
    const [{ due }] = await db.as(ben, (q) => q<{ due: string }>("select (public.keep_loan_longer($1) - current_date)::int as due", [loan]));
    expect(due).toBe(16);
    expect(await kinds(ben)).not.toContain("loan_due");
    expect(await kinds(owner)).toContain("loan_more_time");
    await expect(db.as(ben, (q) => q("select public.keep_loan_longer($1)", [loan]))).rejects.toThrow(/loan_no_more_time/);
  });

  it("tell the owner once when the day has passed", async () => {
    await db.admin("update public.book_loans set due_on = current_date - 1 where id = $1", [loan]);
    expect(await remind()).toBe(1);
    expect(await remind()).toBe(0);
    expect(await kinds(owner)).toContain("loan_past_due");
    expect(await kinds(ben)).not.toContain("loan_past_due");
    await giveBack(owner, loan);
    expect(await kinds(owner)).not.toContain("loan_past_due");
  });

  it("leave a loan with no date alone", async () => {
    const id = await ask(ben, comicCopy);
    await answer(owner, id, true);
    expect((await borrowing(ben))[0].due_on).toBeNull();
    expect(await remind()).toBe(0);
    await giveBack(ben, id);
  });

  it("are the server's to send", async () => {
    await expect(db.as(ben, (q) => q("select public.queue_loan_reminders()"))).rejects.toThrow(/permission denied/);
  });
});

describe("when something else ends it", () => {
  it("a copy made private leaves the shelf and its line, and can't be lent", async () => {
    const id = await ask(ben, comicCopy);
    await db.as(owner, (q) => q("update public.user_books set private = true where id = $1", [comicCopy]));
    expect(await friends(ben, comic)).toEqual([]);
    expect(await borrowing(ben)).toEqual([]);
    expect(await kinds(owner)).not.toContain("loan_request");
    await expect(answer(owner, id, true)).rejects.toThrow(/loan_no_request/);
    await expect(lend(owner, comicCopy, true)).rejects.toThrow(/loan_private/);
    await db.as(owner, (q) => q("update public.user_books set private = false where id = $1", [comicCopy]));
    expect(await friends(ben, comic)).toEqual([]);
  });

  it("an owner whose library is only theirs isn't on the shelf", async () => {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [owner]);
    expect(await friends(ben)).toEqual([]);
    await expect(ask(ben, copy)).rejects.toThrow(/loan_not_lending/);
    await db.admin("update public.user_settings set shelf_visibility = 'friends' where user_id = $1", [owner]);
  });

  it("taking it off the shelf lets the line go and keeps the loan", async () => {
    const held = await ask(ben, copy);
    await answer(owner, held, true);
    await ask(dee, copy);
    await lend(owner, copy, false);
    expect(await borrowing(dee)).toEqual([]);
    expect(await borrowing(ben)).toHaveLength(1);
    expect((await lending(owner, book))[0]).toMatchObject({ on: false, loan: { id: held }, waiting: [] });
    await giveBack(ben, held);
    expect(await lending(owner, book)).toEqual([]);
  });

  it("the end of a friendship closes requests, and a book that is out stays on both lists", async () => {
    await lend(owner, copy, true);
    await db.admin("delete from app.notify_log");
    const held = await ask(ben, copy);
    await answer(owner, held, true);
    await ask(far, copy);
    await db.admin("delete from public.friendships where addressee_id in ($1, $2) and requester_id = $3", [ben, far, owner]);
    expect(await borrowing(far)).toEqual([]);
    expect(await kinds(owner)).not.toContain("loan_request");
    expect(await borrowing(ben)).toHaveLength(1);
    expect((await lending(owner, book))[0].loan).toMatchObject({ id: held, person: { id: ben } });
    expect(await friends(ben)).toEqual([]);
  });

  it("the copy leaving the library takes everything about it along", async () => {
    await db.admin("delete from public.user_books where id = $1", [copy]);
    expect(await borrowing(ben)).toEqual([]);
    expect(await db.admin("select 1 from public.notifications where kind like 'loan%' and read_at is null and data ->> 'book_id' = $1", [book])).toEqual([]);
  });
});

describe("free to share", () => {
  it("lists books with a free edition, yours first, and no others", async () => {
    await db.admin(
      `insert into public.books (title, gutenberg_id, librivox_id, standard_ebooks_id) values
       ('A Free Ebook', 84, null, 'mary-shelley/a-free-ebook'), ('B Free Audiobook', null, 77, null), ('C Free Both', 85, 78, null),
       ('D Only On Gutenberg', 86, null, null)`,
    );
    const [mine] = await db.admin<{ id: string }>("select id from public.books where title = 'C Free Both'");
    await db.as(dee, (q) => q("insert into public.user_books (book_id, status) values ($1, 'finished')", [mine.id]));
    const rows = await db.as(dee, (q) => q<{ title: string; ebook: boolean; audiobook: boolean; mine: boolean }>("select title, ebook, audiobook, mine from public.free_to_share(10)"));
    expect(rows).toEqual([
      { title: "C Free Both", ebook: true, audiobook: true, mine: true },
      { title: "A Free Ebook", ebook: true, audiobook: false, mine: false },
      { title: "B Free Audiobook", ebook: false, audiobook: true, mine: false },
    ]);
    await expect(db.as(null, (q) => q("select public.free_to_share(10)"))).rejects.toThrow(/permission denied/);
  });
});
