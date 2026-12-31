import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;

async function state(userId: string) {
  const [row] = await db.as(userId, (q) => q<{ has_logged: boolean; done: boolean }>("select * from public.invite_prompt_state()"));
  return row;
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("reader@example.com");
  friend = await db.createUser("friend@example.com");
  await db.as(reader, (q) => q("insert into public.friendships (addressee_id) values ($1)", [friend]));
  await db.as(friend, (q) => q("update public.friendships set status = 'accepted' where requester_id = $1", [reader]));
});

afterAll(async () => {
  await db?.close();
});

describe("How did you hear about Book Worms?", () => {
  it("saves one of the fixed answers, privately", async () => {
    await db.as(reader, (q) =>
      q("insert into public.signup_answers (heard_from, answered_at) values ('club', now()) on conflict (user_id) do update set heard_from = excluded.heard_from"),
    );
    expect(await db.as(reader, (q) => q("select heard_from from public.signup_answers"))).toEqual([{ heard_from: "club" }]);
    // Not even a friend can read it.
    expect(await db.as(friend, (q) => q("select heard_from from public.signup_answers where user_id = $1", [reader]))).toEqual([]);
    expect(await db.as(null, (q) => q("select heard_from from public.signup_answers")).catch(() => [])).toEqual([]);
  });

  it("refuses typed answers and answers for someone else", async () => {
    await expect(db.as(friend, (q) => q("insert into public.signup_answers (heard_from) values ('my cousin Dave')"))).rejects.toThrow();
    await expect(
      db.as(friend, (q) => q("insert into public.signup_answers (user_id, heard_from) values ($1, 'reddit')", [reader])),
    ).rejects.toThrow();
    const changed = await db.as(friend, (q) => q("update public.signup_answers set heard_from = 'reddit' where user_id = $1 returning user_id", [reader]));
    expect(changed).toEqual([]);
  });

  it("goes with the account", async () => {
    const gone = await db.createUser("gone@example.com");
    await db.as(gone, (q) => q("insert into public.signup_answers (heard_from) values ('search')"));
    await db.admin("delete from auth.users where id = $1", [gone]);
    expect(await db.admin("select 1 from public.signup_answers where user_id = $1", [gone])).toEqual([]);
  });
});

describe("Invite a friend or your club", () => {
  it("waits for the reader's first log", async () => {
    expect(await state(friend)).toEqual({ has_logged: false, done: false });
    await db.as(friend, async (q) => {
      const [{ id: bookId }] = await q<{ id: string }>("select public.upsert_book('Piranesi') as id");
      const [{ id: entryId }] = await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]);
      await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 12)", [entryId]);
    });
    expect(await state(friend)).toEqual({ has_logged: true, done: false });
    // A friend's log doesn't count as yours.
    expect((await state(reader)).has_logged).toBe(false);
  });

  it("stays put away once closed, keeping the sign-up answer", async () => {
    await db.as(reader, (q) =>
      q("insert into public.signup_answers (invite_prompt_done_at) values (now()) on conflict (user_id) do update set invite_prompt_done_at = excluded.invite_prompt_done_at"),
    );
    expect((await state(reader)).done).toBe(true);
    expect(await db.as(reader, (q) => q("select heard_from from public.signup_answers"))).toEqual([{ heard_from: "club" }]);
    expect((await state(friend)).done).toBe(false);
  });
});

describe("Set your reading goal", () => {
  it("remembers the year the card was closed for, privately, and keeps the other answers", async () => {
    const close = (who: string, year: number) =>
      db.as(who, (q) =>
        q("insert into public.signup_answers (goal_prompt_closed_for) values ($1) on conflict (user_id) do update set goal_prompt_closed_for = excluded.goal_prompt_closed_for", [year]),
      );
    await close(reader, 2027);
    await close(friend, 2027);
    await close(friend, 2028);
    expect(await db.as(reader, (q) => q("select heard_from, goal_prompt_closed_for from public.signup_answers"))).toEqual([
      { heard_from: "club", goal_prompt_closed_for: 2027 },
    ]);
    expect(await db.as(friend, (q) => q("select goal_prompt_closed_for from public.signup_answers"))).toEqual([{ goal_prompt_closed_for: 2028 }]);
    await expect(close(friend, 27)).rejects.toThrow();
  });
});

describe("Make it yours", () => {
  it("remembers on the account that it was opened, privately, and keeps the other answers", async () => {
    const seen = (userId: string) => db.as(userId, (q) => q<{ seen: boolean }>("select make_it_yours_seen_at is not null as seen from public.signup_answers"));
    // Someone who answered nothing at sign-up has no row yet; neither counts as opened.
    const older = await db.createUser("older@example.com");
    expect(await seen(older)).toEqual([]);
    expect(await seen(reader)).toEqual([{ seen: false }]);

    for (const who of [older, reader]) {
      await db.as(who, (q) =>
        q("insert into public.signup_answers (make_it_yours_seen_at) values (now()) on conflict (user_id) do update set make_it_yours_seen_at = excluded.make_it_yours_seen_at"),
      );
      expect(await seen(who)).toEqual([{ seen: true }]);
    }
    expect(await db.as(reader, (q) => q("select heard_from, invite_prompt_done_at is not null as put_away from public.signup_answers"))).toEqual([
      { heard_from: "club", put_away: true },
    ]);
    expect(await db.as(friend, (q) => q("select 1 from public.signup_answers where user_id = $1", [reader]))).toEqual([]);
  });
});
