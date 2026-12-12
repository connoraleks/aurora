import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string; // the person changing their settings
let friend: string; // friends with reader
let clubmate: string; // shares a club with reader
let stranger: string; // no connection

let clubId: string;
let bookId: string;

async function makeFriends(a: string, b: string) {
  await db.as(a, (q) => q("insert into public.friendships (addressee_id) values ($1)", [b]));
  await db.as(b, (q) => q("update public.friendships set status = 'accepted' where requester_id = $1", [a]));
}

async function setSettings(userId: string, values: Record<string, unknown>) {
  const cols = Object.keys(values);
  await db.as(userId, (q) =>
    q(
      `insert into public.user_settings (${cols.join(", ")}) values (${cols.map((_, i) => `$${i + 1}`).join(", ")})
       on conflict (user_id) do update set ${cols.map((c) => `${c} = excluded.${c}`).join(", ")}`,
      Object.values(values),
    ),
  );
}

async function visibleShelfCount(viewer: string, owner: string) {
  const rows = await db.as(viewer, (q) => q("select id from public.user_books where user_id = $1", [owner]));
  return rows.length;
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("reader@example.com");
  friend = await db.createUser("friend@example.com");
  clubmate = await db.createUser("clubmate@example.com");
  stranger = await db.createUser("stranger@example.com");

  await makeFriends(reader, friend);

  clubId = await db.as(reader, async (q) => {
    const [row] = await q<{ id: string }>("select public.create_club('Night Owls', null) as id");
    return row.id;
  });
  const code = await db.as(reader, async (q) => {
    const [row] = await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]);
    return row.code;
  });
  await db.as(clubmate, (q) => q("select public.redeem_club_invite($1)", [code]));

  bookId = await db.as(reader, async (q) => {
    const [row] = await q<{ id: string }>("insert into public.books (title) values ('The Hobbit') returning id");
    return row.id;
  });
  await db.as(reader, (q) => q("insert into public.user_books (book_id, status) values ($1, 'reading')", [bookId]));
});

afterAll(async () => {
  await db?.close();
});

describe("user_settings", () => {
  it("is private to its owner", async () => {
    await setSettings(reader, { theme: "paper" });
    const mine = await db.as(reader, (q) => q("select theme from public.user_settings"));
    expect(mine).toEqual([{ theme: "paper" }]);
    const theirs = await db.as(friend, (q) => q("select theme from public.user_settings where user_id = $1", [reader]));
    expect(theirs).toEqual([]);
  });

  it("can't be written for someone else", async () => {
    await expect(
      db.as(stranger, (q) => q("insert into public.user_settings (user_id, theme) values ($1, 'paper')", [reader])),
    ).rejects.toThrow();
  });

  it("rejects values outside the allowed set", async () => {
    await expect(setSettings(reader, { theme: "neon" })).rejects.toThrow();
    await expect(setSettings(reader, { backdrop_intensity: 400 })).rejects.toThrow();
  });
});

describe("shelf visibility", () => {
  it("defaults to friends and clubmates", async () => {
    expect(await visibleShelfCount(friend, reader)).toBe(1);
    expect(await visibleShelfCount(clubmate, reader)).toBe(1);
    expect(await visibleShelfCount(stranger, reader)).toBe(0);
  });

  it("everyone: any signed-in reader can see it", async () => {
    await setSettings(reader, { shelf_visibility: "everyone" });
    expect(await visibleShelfCount(stranger, reader)).toBe(1);
  });

  it("friends: clubmates no longer see it", async () => {
    await setSettings(reader, { shelf_visibility: "friends" });
    expect(await visibleShelfCount(friend, reader)).toBe(1);
    expect(await visibleShelfCount(clubmate, reader)).toBe(0);
  });

  it("only me: nobody else sees it, but I still do", async () => {
    await setSettings(reader, { shelf_visibility: "only_me" });
    expect(await visibleShelfCount(friend, reader)).toBe(0);
    expect(await visibleShelfCount(clubmate, reader)).toBe(0);
    expect(await visibleShelfCount(reader, reader)).toBe(1);
    await setSettings(reader, { shelf_visibility: "friends_and_clubs" });
  });
});

describe("friend requests", () => {
  it("nobody: requests are refused", async () => {
    await setSettings(clubmate, { friend_requests_from: "nobody" });
    await expect(db.as(stranger, (q) => q("insert into public.friendships (addressee_id) values ($1)", [clubmate]))).rejects.toThrow();
  });

  it("clubmates: only people in a shared club can ask", async () => {
    await setSettings(clubmate, { friend_requests_from: "clubmates" });
    await expect(db.as(stranger, (q) => q("insert into public.friendships (addressee_id) values ($1)", [clubmate]))).rejects.toThrow();
    await db.as(reader, (q) => q("insert into public.friendships (addressee_id) values ($1)", [clubmate]));
    const rows = await db.as(clubmate, (q) => q("select status from public.friendships where requester_id = $1", [reader]));
    expect(rows).toEqual([{ status: "pending" }]);
  });
});

describe("reading defaults", () => {
  it("new shelf entries take the default format and spoiler shield", async () => {
    await setSettings(friend, { default_format: "audiobook", default_spoiler_shield: false });
    const [row] = await db.as(friend, (q) =>
      q<{ format: string; spoiler_shield: boolean }>(
        "insert into public.user_books (book_id) values ($1) returning format, spoiler_shield",
        [bookId],
      ),
    );
    expect(row).toEqual({ format: "audiobook", spoiler_shield: false });
  });

  it("without settings, new entries keep the shield on", async () => {
    const [row] = await db.as(stranger, (q) =>
      q<{ format: string | null; spoiler_shield: boolean }>(
        "insert into public.user_books (book_id) values ($1) returning format, spoiler_shield",
        [bookId],
      ),
    );
    expect(row).toEqual({ format: null, spoiler_shield: true });
  });
});

describe("profiles.favorite_genres", () => {
  it("saves short genre tags and rejects long ones", async () => {
    await db.as(reader, (q) => q("update public.profiles set favorite_genres = '{Fantasy,Mystery}' where id = auth.uid()"));
    const [row] = await db.admin<{ favorite_genres: string[] }>("select favorite_genres from public.profiles where id = $1", [reader]);
    expect(row.favorite_genres).toEqual(["Fantasy", "Mystery"]);
    await expect(
      db.as(reader, (q) => q("update public.profiles set favorite_genres = array[repeat('x', 40)] where id = auth.uid()")),
    ).rejects.toThrow();
  });
});

describe("delete_my_account", () => {
  it("can't be called signed out", async () => {
    await expect(db.as(null, (q) => q("select public.delete_my_account()"))).rejects.toThrow();
  });

  it("removes the person, hands their club on, and deletes clubs nobody else is in", async () => {
    const solo = await db.as(reader, async (q) => {
      const [row] = await q<{ id: string }>("select public.create_club('Just me', null) as id");
      return row.id;
    });
    const [clubBook] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [
        clubId,
        bookId,
      ]),
    );
    await db.as(reader, (q) => q("insert into public.comments (club_book_id, body) values ($1, 'Loved the riddles')", [clubBook.id]));

    await db.as(reader, (q) => q("select public.delete_my_account()"));

    expect(await db.admin("select 1 from auth.users where id = $1", [reader])).toEqual([]);
    expect(await db.admin("select 1 from public.profiles where id = $1", [reader])).toEqual([]);
    expect(await db.admin("select 1 from public.user_books where user_id = $1", [reader])).toEqual([]);
    expect(await db.admin("select 1 from public.user_settings where user_id = $1", [reader])).toEqual([]);
    expect(await db.admin("select 1 from public.friendships where $1 in (requester_id, addressee_id)", [reader])).toEqual([]);

    // The shared club lives on with the clubmate as owner; the solo club is gone.
    const members = await db.admin<{ user_id: string; role: string }>(
      "select user_id, role from public.club_memberships where club_id = $1",
      [clubId],
    );
    expect(members).toEqual([{ user_id: clubmate, role: "owner" }]);
    expect(await db.admin("select 1 from public.clubs where id = $1", [solo])).toEqual([]);

    // Their comment stays for the club, without an author.
    const comments = await db.admin<{ author_id: string | null }>("select author_id from public.comments where club_id = $1", [clubId]);
    expect(comments).toEqual([{ author_id: null }]);
  });
  it("isn't blocked by any table that points at a person", async () => {
    // Every foreign key to auth.users or profiles must cascade or clear, or deleting
    // an account fails for anyone who has a row in that table. New tables must follow suit.
    const blocking = await db.admin<{ name: string }>(
      `select c.conrelid::regclass::text || '.' || c.conname as name
       from pg_constraint c
       where c.contype = 'f'
         and c.confrelid in ('auth.users'::regclass, 'public.profiles'::regclass)
         and c.confdeltype not in ('c', 'n', 'd')
       order by 1`,
    );
    expect(blocking).toEqual([]);
  });
});

describe("profile_access", () => {
  it("tells a viewer whether they can see the shelf and send a request", async () => {
    await setSettings(friend, { shelf_visibility: "friends", friend_requests_from: "nobody" });
    const [row] = await db.as(stranger, (q) => q("select * from public.profile_access($1)", [friend]));
    expect(row).toEqual({ can_see_shelf: false, accepts_friend_requests: false });
    await setSettings(friend, { shelf_visibility: "everyone", friend_requests_from: "everyone" });
    const [open] = await db.as(stranger, (q) => q("select * from public.profile_access($1)", [friend]));
    expect(open).toEqual({ can_see_shelf: true, accepts_friend_requests: true });
  });
});
