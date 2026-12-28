import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let member: string;
let friend: string;
let stranger: string;
let private_: string;
let blocker: string;
let clubId: string;

const rpc = <T extends Record<string, unknown>>(user: string, sql: string, params: unknown[] = []) =>
  db.as(user, (q) => q<T>(sql, params));

const invite = (as: string, who: string) =>
  rpc<{ id: string }>(as, "select public.invite_to_club($1, $2) as id", [clubId, who]).then((r) => r[0].id);

const notes = (user: string) =>
  rpc<{ kind: string; read_at: string | null; data: Record<string, unknown> }>(
    user,
    "select kind, read_at, data from public.notifications where kind = 'club_invite'",
  );

async function befriend(a: string, b: string) {
  const [f] = await rpc<{ id: string }>(a, "insert into public.friendships (addressee_id) values ($1) returning id", [b]);
  await rpc(b, "update public.friendships set status = 'accepted' where id = $1", [f.id]);
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("i-owner@example.com", { full_name: "Olive Owner" });
  member = await db.createUser("i-member@example.com", { full_name: "Mo Member" });
  friend = await db.createUser("i-friend@example.com", { full_name: "Fran Friend" });
  stranger = await db.createUser("i-stranger@example.com", { full_name: "Sam Stranger" });
  private_ = await db.createUser("i-private@example.com", { full_name: "Pat Private" });
  blocker = await db.createUser("i-blocker@example.com", { full_name: "Bea Blocker" });
  await db.admin("update public.profiles set onboarded_at = now()");
  await db.admin("insert into public.user_settings (user_id, friend_requests_from) values ($1, 'nobody')", [private_]);

  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Night Owls', null) as id"))[0].id);
  const code = await db.as(owner, async (q) => (await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]))[0].code);
  await rpc(member, "select public.redeem_club_invite($1)", [code]);
  await befriend(owner, friend);
  await befriend(private_, member);
});

afterAll(async () => {
  await db?.close();
});

describe("sending", () => {
  it("lists friends with no query, and finds others by name", async () => {
    const friends = await rpc<{ id: string; state: string; is_friend: boolean }>(owner, "select * from public.club_invite_options($1)", [clubId]);
    expect(friends.map((f) => f.id)).toEqual([friend]);
    expect(friends[0].state).toBe("can_invite");

    const found = await rpc<{ id: string }>(owner, "select * from public.club_invite_options($1, 'sam')", [clubId]);
    expect(found.map((f) => f.id)).toEqual([stranger]);
    // Someone who only takes requests from nobody never shows up in a stranger's search.
    expect(await rpc(owner, "select * from public.club_invite_options($1, 'pat')", [clubId])).toHaveLength(0);
  });

  it("only lets admins invite", async () => {
    await expect(invite(member, friend)).rejects.toThrow(/only club admins/);
    expect(await rpc(member, "select * from public.club_invite_options($1)", [clubId])).toHaveLength(0);
  });

  it("respects privacy settings and membership", async () => {
    await expect(invite(owner, private_)).rejects.toThrow(/can't invite/);
    await expect(invite(owner, member)).rejects.toThrow(/already in this club/);
  });

  it("notifies the invitee, and refuses a second invite while one waits", async () => {
    await invite(owner, friend);
    const [n] = await notes(friend);
    expect(n.data.club_name).toBe("Night Owls");
    expect(n.data.actor_name).toBe("Olive Owner");
    await expect(invite(owner, friend)).rejects.toThrow(/already invited/);
    const options = await rpc<{ state: string }>(owner, "select * from public.club_invite_options($1)", [clubId]);
    expect(options[0].state).toBe("invited");
  });
});

describe("answering", () => {
  it("shows the invite with the club's details, and accepting joins the club", async () => {
    const [mine] = await rpc<{ id: string; club_name: string; member_count: number; inviter_username: string }>(
      friend,
      "select * from public.my_club_invites()",
    );
    expect(mine.club_name).toBe("Night Owls");
    expect(mine.member_count).toBe(2);
    await rpc(friend, "select public.respond_to_club_invite($1, true)", [mine.id]);
    const [joined] = await db.admin<{ role: string }>("select role from public.club_memberships where club_id = $1 and user_id = $2", [clubId, friend]);
    expect(joined.role).toBe("member");
    expect((await notes(friend))[0].read_at).not.toBeNull();
    expect(await rpc(friend, "select * from public.my_club_invites()")).toHaveLength(0);
    const [joins] = await db.admin<{ n: number }>("select count(*)::int as n from app.club_invite_joins where inviter_id = $1", [owner]);
    expect(joins.n).toBe(2); // the link join (member) and this one
  });

  it("can't be answered twice or by someone else", async () => {
    const id = await invite(owner, stranger);
    await expect(rpc(member, "select public.respond_to_club_invite($1, true)", [id])).rejects.toThrow(/no longer open/);
    await rpc(stranger, "select public.respond_to_club_invite($1, false)", [id]);
    await expect(rpc(stranger, "select public.respond_to_club_invite($1, true)", [id])).rejects.toThrow(/no longer open/);
    expect(await db.admin("select 1 from public.club_memberships where club_id = $1 and user_id = $2", [clubId, stranger])).toHaveLength(0);
  });

  it("takes back a decline, for a few minutes and only by who declined", async () => {
    const undo = (as: string, id: string) => rpc(as, "select public.undo_decline_club_invite($1)", [id]);
    const [{ id }] = await db.admin<{ id: string }>("select id from public.club_member_invites where invitee_id = $1", [stranger]);
    await expect(undo(owner, id)).rejects.toThrow(/no longer open/);
    await undo(stranger, id);
    expect(await rpc(stranger, "select * from public.my_club_invites()")).toHaveLength(1);
    await expect(undo(stranger, id)).rejects.toThrow(/no longer open/); // nothing to take back

    await rpc(stranger, "select public.respond_to_club_invite($1, false)", [id]);
    await db.admin("update public.club_member_invites set responded_at = now() - interval '11 minutes' where id = $1", [id]);
    await expect(undo(stranger, id)).rejects.toThrow(/no longer open/);
  });

  it("waits a week before the same club can invite someone who declined", async () => {
    await expect(invite(owner, stranger)).rejects.toThrow(/declined recently/);
    await db.admin("update public.club_member_invites set responded_at = now() - interval '8 days' where invitee_id = $1", [stranger]);
    await invite(owner, stranger);
    expect(await rpc(stranger, "select * from public.my_club_invites()")).toHaveLength(1);
  });

  it("lets an admin cancel, which removes the notification", async () => {
    const [pending] = await rpc<{ id: string }>(owner, "select * from public.club_pending_invites($1)", [clubId]);
    await rpc(owner, "select public.cancel_club_invite($1)", [pending.id]);
    expect(await notes(stranger)).toHaveLength(0);
    expect(await rpc(stranger, "select * from public.my_club_invites()")).toHaveLength(0);
  });
});

describe("blocks", () => {
  it("can't invite across a block, and blocking withdraws a waiting invite", async () => {
    await invite(owner, blocker);
    expect(await rpc(blocker, "select * from public.my_club_invites()")).toHaveLength(1);
    await rpc(blocker, "insert into public.blocks (blocked_id) values ($1)", [owner]);
    expect(await rpc(blocker, "select * from public.my_club_invites()")).toHaveLength(0);
    await expect(invite(owner, blocker)).rejects.toThrow(/can't invite/);
    expect(await rpc(owner, "select * from public.club_invite_options($1, 'bea')", [clubId])).toHaveLength(0);
  });

  it("joining through a link settles a waiting invite", async () => {
    const other = await db.createUser("i-linker@example.com", { full_name: "Lin Linker" });
    await db.admin("update public.profiles set onboarded_at = now() where id = $1", [other]);
    await invite(owner, other);
    const code = await db.as(owner, async (q) => (await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]))[0].code);
    await rpc(other, "select public.redeem_club_invite($1)", [code]);
    expect(await rpc(other, "select * from public.my_club_invites()")).toHaveLength(0);
  });
});
