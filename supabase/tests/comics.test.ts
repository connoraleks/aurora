import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let other: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("comics@example.com");
  other = await db.createUser("comics-other@example.com");
});

afterAll(async () => {
  await db?.close();
});

const addIssue = (user: string, metronId: string, number: string, position: number) =>
  db.as(user, async (q) => {
    const [row] = await q<{ id: string }>(
      "select public.upsert_comic($1, 'issue', $2, '77', 'Saga', $3, $4, null, '{Brian K. Vaughan}', null, 2012, 24) as id",
      [`Saga #${number}`, metronId, number, position],
    );
    return row.id;
  });

describe("upsert_comic", () => {
  it("matches on the Metron id and keeps issue details", async () => {
    const first = await addIssue(reader, "1001", "1", 1);
    const again = await addIssue(other, "1001", "1", 1);
    expect(again).toBe(first);
    const [book] = await db.admin<{ comic_kind: string; issue_number: string; series_name: string; metron_series_id: string }>(
      "select comic_kind, issue_number, series_name, metron_series_id from public.books where id = $1",
      [first],
    );
    expect(book).toEqual({ comic_kind: "issue", issue_number: "1", series_name: "Saga", metron_series_id: "77" });
  });

  it("can't turn an ordinary book found by its ISBN into a comic", async () => {
    const novel = await db.as(reader, async (q) =>
      (await q<{ id: string }>("select public.upsert_book('A Novel', p_isbn13 => '9780000000019') as id"))[0].id,
    );
    const found = await db.as(other, async (q) =>
      (await q<{ id: string }>("select public.upsert_comic('Not a comic', 'issue', null, '1', 'Fake', '9', 9, null, '{}', null, null, null, '9780000000019') as id"))[0].id,
    );
    expect(found).toBe(novel);
    const [book] = await db.admin("select comic_kind, issue_number, series_name from public.books where id = $1", [novel]);
    expect(book).toEqual({ comic_kind: null, issue_number: null, series_name: null });
  });
});

describe("mark_books_read", () => {
  it("shelves and finishes a run of issues, skipping ones already read", async () => {
    const ids = [await addIssue(reader, "1002", "2", 2), await addIssue(reader, "1003", "3", 3)];
    const done = await db.as(reader, async (q) => {
      const [row] = await q<{ n: number }>("select public.mark_books_read($1::uuid[], '2026-03-01') as n", [ids]);
      return row.n;
    });
    expect(done).toBe(2);
    const again = await db.as(reader, async (q) => {
      const [row] = await q<{ n: number }>("select public.mark_books_read($1::uuid[]) as n", [ids]);
      return row.n;
    });
    expect(again).toBe(0);
    const rows = await db.admin<{ status: string; finished_on: string }>(
      "select status, to_char(finished_on, 'YYYY-MM-DD') as finished_on from public.user_books where user_id = $1 and book_id = any($2::uuid[])",
      [reader, ids],
    );
    expect(rows).toEqual([
      { status: "finished", finished_on: "2026-03-01" },
      { status: "finished", finished_on: "2026-03-01" },
    ]);
  });

  it("only touches the caller's own shelf", async () => {
    const id = await addIssue(other, "1004", "4", 4);
    await db.as(other, (q) => q("select public.mark_books_read($1::uuid[])", [[id]]));
    const rows = await db.admin("select 1 from public.user_books where user_id = $1 and book_id = $2", [reader, id]);
    expect(rows).toHaveLength(0);
  });
});

describe("issues and book counts", () => {
  it("leaves single issues out of the profile's books count", async () => {
    const novel = await db.as(reader, async (q) => (await q<{ id: string }>("select public.upsert_book('Saga Vol. 1') as id"))[0].id);
    await db.as(reader, (q) => q("select public.mark_books_read($1::uuid[], current_date)", [[novel]]));
    const [summary] = await db.as(reader, (q) =>
      q<{ books_all_time: number }>("select books_all_time from public.reader_summary($1)", [reader]),
    );
    // Three issues and one book finished: only the book counts.
    expect(summary.books_all_time).toBe(1);
  });
});

describe("set_book_comic_kind", () => {
  it("lets a reader with the book say it's a graphic novel, once", async () => {
    const book = await db.as(other, async (q) => (await q<{ id: string }>("select public.upsert_book('Maus') as id"))[0].id);
    await expect(db.as(reader, (q) => q("select public.set_book_comic_kind($1, 'graphic_novel')", [book]))).rejects.toThrow(
      /library first/,
    );
    await db.as(reader, (q) => q("insert into public.user_books (book_id) values ($1)", [book]));
    await db.as(reader, (q) => q("select public.set_book_comic_kind($1, 'graphic_novel')", [book]));
    await expect(db.as(reader, (q) => q("select public.set_book_comic_kind($1, 'manga')", [book]))).rejects.toThrow(/already set/);
    // Whoever added it can still fix it.
    await db.as(other, (q) => q("insert into public.user_books (book_id) values ($1)", [book]));
    await db.as(other, (q) => q("select public.set_book_comic_kind($1, 'manga')", [book]));
    const [row] = await db.admin<{ comic_kind: string }>("select comic_kind from public.books where id = $1", [book]);
    expect(row.comic_kind).toBe("manga");
  });
});

describe("set_comic_collects", () => {
  const addTrade = (user: string, metronId: string) =>
    db.as(user, async (q) => {
      const [row] = await q<{ id: string }>(
        "select public.upsert_comic('World War Hulk HC', 'collected', $1, '88', 'World War Hulk (2008)', '1', 1) as id",
        [metronId],
      );
      return row.id;
    });

  it("records a trade's issues once, and a reader's shelf can find trades by issue", async () => {
    const trade = await addTrade(reader, "2001");
    const set = (ids: string[], label: string) =>
      db.as(reader, async (q) => (await q<{ ok: boolean }>("select public.set_comic_collects($1, $2::text[], $3) as ok", [trade, ids, label]))[0].ok);
    expect(await set(["1002", "1003", "nope"], "Saga #2–3")).toBe(true);
    // Filled once: a second call (from anyone) changes nothing.
    expect(await set(["9"], "Something else")).toBe(false);
    const [row] = await db.admin<{ collects_metron_ids: string[]; collects_label: string }>(
      "select collects_metron_ids, collects_label from public.books where id = $1",
      [trade],
    );
    expect(row).toEqual({ collects_metron_ids: ["1002", "1003"], collects_label: "Saga #2–3" });

    await db.as(reader, (q) => q("insert into public.user_books (book_id) values ($1)", [trade]));
    const found = await db.as(reader, (q) =>
      q<{ title: string }>(
        "select b.title from public.user_books ub join public.books b on b.id = ub.book_id where ub.user_id = $1 and b.collects_metron_ids && $2::text[]",
        [reader, ["1003"]],
      ),
    );
    expect(found).toEqual([{ title: "World War Hulk HC" }]);
  });

  it("only fills Metron collected editions", async () => {
    const issue = await addIssue(reader, "2002", "9", 9);
    const ok = await db.as(reader, async (q) => (await q<{ ok: boolean }>("select public.set_comic_collects($1, '{1}', 'Saga #1') as ok", [issue]))[0].ok);
    expect(ok).toBe(false);
    const novel = await db.as(reader, async (q) => (await q<{ id: string }>("select public.upsert_book('Not a trade') as id"))[0].id);
    const ok2 = await db.as(reader, async (q) => (await q<{ ok: boolean }>("select public.set_comic_collects($1, '{1}', 'Saga #1') as ok", [novel]))[0].ok);
    expect(ok2).toBe(false);
  });
});

describe("trade links from the Grand Comics Database", () => {
  const addBooksTabTrade = (title: string, isbn: string, subjects: string[]) =>
    db.as(reader, async (q) => {
      const [row] = await q<{ id: string }>("select public.upsert_book($1, '{}', null, null, 2008, 200, $2) as id", [title, isbn]);
      await q("insert into public.user_books (book_id) values ($1)", [row.id]);
      return row.id;
    }).then(async (id) => {
      await db.admin("update public.books set subjects = $2 where id = $1", [id, subjects]);
      return id;
    });

  it("lists shelved comics with an ISBN, saves what was found, and asks once", async () => {
    const trade = await addBooksTabTrade("World War Hulk", "9780785131236", ["graphic-novels"]);
    const novel = await addBooksTabTrade("A Novel", "9780000000002", ["fantasy"]);

    // Only the website's server may ask or save.
    await expect(db.as(reader, (q) => q("select * from public.trade_link_batch(10)"))).rejects.toThrow();
    await expect(db.as(reader, (q) => q("select public.set_trade_collects($1, '1', '{1}', 'x')", [trade]))).rejects.toThrow();

    const batch = await db.asServer((q) => q<{ id: string; isbn13: string }>("select id, isbn13 from public.trade_link_batch(50)"));
    expect(batch.map((b) => b.id)).toContain(trade);
    expect(batch.map((b) => b.id)).not.toContain(novel);
    expect(await db.asServer((q) => q("select id from public.trade_link_due($1)", [trade]))).toHaveLength(1);

    const ok = await db.asServer(async (q) =>
      (await q<{ ok: boolean }>("select public.set_trade_collects($1, '355012', $2::text[], 'World War Hulk #1–5') as ok", [
        trade,
        ["31", "32", "32", "bad", "33"],
      ]))[0].ok,
    );
    expect(ok).toBe(true);
    const [row] = await db.admin<{ gcd_id: string; collects_metron_ids: string[]; collects_label: string; checked: boolean }>(
      "select gcd_id, collects_metron_ids, collects_label, collects_checked_at is not null as checked from public.books where id = $1",
      [trade],
    );
    expect(row).toEqual({ gcd_id: "355012", collects_metron_ids: ["31", "32", "33"], collects_label: "World War Hulk #1–5", checked: true });
    // Linked now: not due again, and a later save doesn't overwrite it.
    expect(await db.asServer((q) => q("select id from public.trade_link_due($1)", [trade]))).toHaveLength(0);
    await db.asServer((q) => q("select public.set_trade_collects($1, null, '{9}', 'Other #1')", [trade]));
    const [again] = await db.admin<{ collects_label: string }>("select collects_label from public.books where id = $1", [trade]);
    expect(again.collects_label).toBe("World War Hulk #1–5");
  });

  it("marks a book asked when nothing was found, and keeps the label without Metron ids", async () => {
    const missing = await addBooksTabTrade("Unknown Trade", "9780000000019", ["graphic-novels"]);
    await db.asServer((q) => q("select public.set_trade_collects($1, null, null, null)", [missing]));
    expect(await db.asServer((q) => q("select id from public.trade_link_due($1)", [missing]))).toHaveLength(0);
    // 90 days later it's asked again (the database grows).
    await db.admin("update public.books set collects_checked_at = now() - interval '91 days' where id = $1", [missing]);
    expect(await db.asServer((q) => q("select id from public.trade_link_due($1)", [missing]))).toHaveLength(1);

    const labelOnly = await addBooksTabTrade("Label Only", "9780000000026", ["graphic-novels"]);
    await db.asServer((q) => q("select public.set_trade_collects($1, '7', '{}', 'Saga #1–6')", [labelOnly]));
    const [row] = await db.admin<{ collects_metron_ids: string[] | null; collects_label: string }>(
      "select collects_metron_ids, collects_label from public.books where id = $1",
      [labelOnly],
    );
    expect(row).toEqual({ collects_metron_ids: null, collects_label: "Saga #1–6" });
  });

  it("never touches single issues", async () => {
    const issue = await addIssue(reader, "2003", "10", 10);
    const ok = await db.asServer(async (q) => (await q<{ ok: boolean }>("select public.set_trade_collects($1, '1', '{1}', 'Saga #1') as ok", [issue]))[0].ok);
    expect(ok).toBe(false);
  });
});
