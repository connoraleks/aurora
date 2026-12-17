import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let me: string;
let clubmate: string;
let inviter: string;
let joiner: string;
let friend: string;
let friendOfFriend: string;
let popular: string;
let pending: string;
let blocked: string;
let private_: string;
let clubsOnly: string;
let halfSignedUp: string;
let stranger: string;

interface Suggestion {
  id: string;
  reason: string;
  club_name: string | null;
  mutual_friends: number;
}

const rpc = <T extends Record<string, unknown>>(user: string | null, sql: string, params: unknown[] = []) =>
  db.as(user, (q) => q<T>(sql, params));

const suggestions = (user: string, limit?: number) =>
  rpc<Suggestion & Record<string, unknown>>(
    user,
    limit === undefined ? "select * from public.friend_suggestions()" : "select * from public.friend_suggestions($1)",
    limit === undefined ? [] : [limit],
  );

async function befriend(a: string, b: string) {
  const [f] = await rpc<{ id: string }>(a, "insert into public.friendships (addressee_id) values ($1) returning id", [b]);
  await rpc(b, "update public.friendships set status = 'accepted' where id = $1", [f.id]);
}

async function club(owner: string, name: string, members: string[]) {
  const id = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club($1, null) as id", [name]))[0].id);
  const code = await db.as(owner, async (q) => (await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [id]))[0].code);
  for (const m of members) await rpc(m, "select public.redeem_club_invite($1)", [code]);
  return id;
}

beforeAll(async () => {
  db = await createTestDb();
  const user = (slug: string, name: string) => db.createUser(`fs-${slug}@example.com`, { full_name: name });
  me = await user("me", "Morgan Me");
  clubmate = await user("clubmate", "Casey Clubmate");
  inviter = await user("inviter", "Ines Inviter");
  joiner = await user("joiner", "Jo Joiner");
  friend = await user("friend", "Fran Friend");
  friendOfFriend = await user("fof", "Felix Fof");
  popular = await user("popular", "Pia Popular");
  pending = await user("pending", "Pat Pending");
  blocked = await user("blocked", "Bo Blocked");
  private_ = await user("private", "Priya Private");
  clubsOnly = await user("clubsonly", "Cleo Clubsonly");
  halfSignedUp = await user("half", "Hal Half");
  stranger = await user("stranger", "Sam Stranger");
  await db.admin("update public.profiles set onboarded_at = now() where id <> $1", [halfSignedUp]);
  await db.admin("insert into public.user_settings (user_id, friend_requests_from) values ($1, 'nobody'), ($2, 'clubmates')", [private_, clubsOnly]);

  // Ines runs a club I joined from her link, with Casey and the half-signed-up Hal in it.
  await club(inviter, "Night Owls", [me, clubmate, halfSignedUp, blocked, private_]);
  // Jo joined my club from my link.
  await club(me, "Early Birds", [joiner]);

  // Fran is my friend; Felix and Pia are friends of hers. Pia is also a friend of Jo's... who isn't mine.
  await befriend(me, friend);
  await befriend(friend, friendOfFriend);
  await befriend(friend, popular);
  await befriend(joiner, popular);
  // Cleo only takes requests from clubmates and shares no club with me, but is a friend of Fran's.
  await befriend(clubsOnly, friend);
  // A request I already sent.
  await rpc(me, "insert into public.friendships (addressee_id) values ($1)", [pending]);
  await befriend(friend, pending);
  // Bo and I are in the same club, with a block between us.
  await rpc(blocked, "insert into public.blocks (blocked_id) values ($1)", [me]);
});

afterAll(async () => {
  await db?.close();
});

describe("friend_suggestions", () => {
  it("lists invite ties first, then clubmates, then friends of friends", async () => {
    const rows = await suggestions(me);
    expect(rows.map((r) => [r.id, r.reason])).toEqual([
      [inviter, "invited_you"],
      [joiner, "joined_from_you"],
      [clubmate, "club"],
      [friendOfFriend, "mutual"],
      [popular, "mutual"],
    ]);
  });

  it("names a shared club and counts friends in common without naming them", async () => {
    const rows = await suggestions(me);
    const by = new Map(rows.map((r) => [r.id, r]));
    expect(by.get(clubmate)?.club_name).toBe("Night Owls");
    expect(by.get(inviter)?.club_name).toBe("Night Owls");
    expect(by.get(friendOfFriend)).toMatchObject({ club_name: null, mutual_friends: 1 });
    expect(Object.keys(rows[0]).sort()).toEqual(["avatar_url", "club_name", "display_name", "id", "mutual_friends", "reason", "username"]);
  });

  it("leaves out friends, pending requests, blocks, private people and unfinished sign-ups", async () => {
    const ids = (await suggestions(me)).map((r) => r.id);
    for (const hidden of [me, friend, pending, blocked, private_, clubsOnly, halfSignedUp, stranger]) {
      expect(ids).not.toContain(hidden);
    }
    // The block hides both ways.
    expect((await suggestions(blocked)).map((r) => r.id)).not.toContain(me);
  });

  it("suggests someone who only takes requests from clubmates once you share a club", async () => {
    const before = (await suggestions(joiner)).map((r) => r.id);
    expect(before).not.toContain(clubsOnly);
    await befriend(joiner, friend);
    expect((await suggestions(joiner)).map((r) => r.id)).not.toContain(clubsOnly);
    await club(clubsOnly, "Page Turners", [joiner]);
    const after = await suggestions(joiner);
    expect(after.find((r) => r.id === clubsOnly)?.reason).toBe("invited_you");
  });

  it("drops a person once a request exists, in either direction", async () => {
    await rpc(clubmate, "insert into public.friendships (addressee_id) values ($1)", [me]);
    expect((await suggestions(me)).map((r) => r.id)).not.toContain(clubmate);
    expect((await suggestions(clubmate)).map((r) => r.id)).not.toContain(me);
  });

  it("keeps the limit between 1 and 20", async () => {
    expect(await suggestions(me, 2)).toHaveLength(2);
    expect(await suggestions(me, 0)).toHaveLength(1);
    expect((await suggestions(me, 500)).length).toBeLessThanOrEqual(20);
  });

  it("is closed to signed-out visitors", async () => {
    await expect(rpc(null, "select * from public.friend_suggestions()")).rejects.toThrow(/permission denied/);
  });
});
