import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let operator: string;
let owner: string;
let member: string;
let stranger: string;
let clubId: string;
let commentId: string;
let replyId: string;
let meetingId: string;

interface InboxRow {
  id: string;
  subject_type: string;
  status: string;
  resolution_note: string | null;
  club_name: string | null;
  target_user_id: string | null;
  target_username: string | null;
  content: string | null;
  content_gone: boolean;
}

const inbox = () => db.as(operator, (q) => q<InboxRow>("select * from public.operator_reports()"));
const resolve = (user: string, report: string, action: string) =>
  db.as(user, (q) => q("select public.operator_resolve_report($1, $2)", [report, action]));
const report = (user: string, type: string, id: string, reason = "harassment") =>
  db.as(user, async (q) =>
    (await q<{ id: string }>("insert into public.reports (subject_type, subject_id, reason) values ($1, $2, $3) returning id", [type, id, reason]))[0].id,
  );

beforeAll(async () => {
  db = await createTestDb();
  // The owner's address is only known to the database as a hash; any account can be made an
  // operator by a row in app.operators.
  operator = await db.createUser("op@example.com", { full_name: "Opal Operator" });
  await db.admin("insert into app.operators (user_id) values ($1)", [operator]);
  owner = await db.createUser("or-owner@example.com", { full_name: "Olive Owner" });
  member = await db.createUser("or-member@example.com", { full_name: "Mo Member" });
  stranger = await db.createUser("or-stranger@example.com");

  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Night Owls', null) as id"))[0].id);
  const code = await db.as(owner, async (q) => (await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]))[0].code);
  await db.as(member, (q) => q("select public.redeem_club_invite($1)", [code]));
  const bookId = await db.as(owner, async (q) =>
    (await q<{ id: string }>("insert into public.books (title, authors) values ('Piranesi', '{Susanna Clarke}') returning id"))[0].id,
  );
  const clubBookId = await db.as(owner, async (q) =>
    (await q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [clubId, bookId]))[0].id,
  );
  commentId = await db.as(member, async (q) =>
    (await q<{ id: string }>("insert into public.comments (club_book_id, body) values ($1, 'something nasty') returning id", [clubBookId]))[0].id,
  );
  replyId = await db.as(owner, async (q) =>
    (await q<{ id: string }>("insert into public.comments (club_book_id, parent_id, body) values ($1, $2, 'please stop') returning id", [clubBookId, commentId]))[0].id,
  );
  meetingId = await db.as(owner, async (q) =>
    (
      await q<{ id: string }>(
        "insert into public.meetings (club_id, title, starts_at, timezone) values ($1, 'Chapter one', now() + interval '3 days', 'UTC') returning id",
        [clubId],
      )
    )[0].id,
  );
});

afterAll(async () => {
  await db?.close();
});

describe("operator reports inbox", () => {
  it("only recognises the owner's email as an operator automatically", async () => {
    const [row] = await db.admin<{ a: boolean; b: boolean }>(
      "select app.operator_email_matches('someone@example.com') as a, app.operator_email_matches(null) as b",
    );
    expect(row).toEqual({ a: false, b: false });
    expect(await db.as(operator, async (q) => (await q<{ ok: boolean }>("select public.is_operator() as ok"))[0].ok)).toBe(true);
    expect(await db.as(member, async (q) => (await q<{ ok: boolean }>("select public.is_operator() as ok"))[0].ok)).toBe(false);
  });

  it("keeps the inbox and its actions to operators", async () => {
    const id = await report(owner, "user", member);
    await expect(db.as(member, (q) => q("select * from public.operator_reports()"))).rejects.toThrow(/not allowed/);
    await expect(resolve(member, id, "dismiss")).rejects.toThrow(/not allowed/);
    await expect(db.as(member, (q) => q("select * from app.operators"))).rejects.toThrow();
    expect(await db.as(member, async (q) => (await q<{ n: number }>("select public.operator_open_report_count() as n"))[0].n)).toBe(0);
    await resolve(operator, id, "dismiss");
  });

  it("tells operators about every report, folded into one unread notification", async () => {
    await db.admin("delete from public.notifications where kind = 'report'");
    const a = await report(stranger, "user", member, "spam");
    const b = await report(owner, "club", clubId, "hate");
    const rows = await db.as(operator, (q) =>
      q<{ kind: string; data: { count: number; reason: string; actor_name?: string } }>("select kind, data from public.notifications where kind = 'report'"),
    );
    expect(rows).toHaveLength(1);
    expect(rows[0].data.count).toBe(2);
    expect(rows[0].data.reason).toBe("hate");
    expect(rows[0].data.actor_name).toBeUndefined();
    // Nobody else hears about it.
    expect(await db.admin("select 1 from public.notifications where kind = 'report' and user_id <> $1", [operator])).toHaveLength(0);
    expect(await db.as(operator, async (q) => (await q<{ n: number }>("select public.operator_open_report_count() as n"))[0].n)).toBe(2);

    await resolve(operator, a, "suspended");
    await resolve(operator, b, "dismiss");
    const after = await inbox();
    expect(after.find((r) => r.id === a)).toMatchObject({ status: "actioned", resolution_note: "Account suspended" });
    expect(after.find((r) => r.id === b)).toMatchObject({ status: "dismissed", club_name: "Night Owls", target_user_id: owner });
    // With nothing open, the notification is cleared.
    expect(await db.admin("select 1 from public.notifications where kind = 'report' and read_at is null")).toHaveLength(0);
  });

  it("shows a reported comment to an operator who isn't in the club, and removes it", async () => {
    const first = await report(owner, "comment", commentId);
    const second = await report(member, "comment", commentId, "hate");
    const row = (await inbox()).find((r) => r.id === first)!;
    expect(row).toMatchObject({ content: "something nasty", content_gone: false, target_user_id: member, club_name: "Night Owls" });

    // An operator can't edit other people's comments directly.
    await expect(db.as(operator, (q) => q("update public.comments set body = 'x' where id = $1 returning id", [commentId]))).resolves.toHaveLength(0);

    await resolve(operator, first, "remove");
    const [comment] = await db.admin<{ body: string; deleted_at: string | null }>("select body, deleted_at from public.comments where id = $1", [commentId]);
    expect(comment.body).toBe("");
    expect(comment.deleted_at).not.toBeNull();
    // Replies stay.
    expect(await db.admin("select 1 from public.comments where id = $1 and deleted_at is null", [replyId])).toHaveLength(1);
    // Both reports about that comment are closed.
    const after = await inbox();
    expect(after.find((r) => r.id === first)).toMatchObject({ status: "actioned", resolution_note: "Content removed", content_gone: true });
    expect(after.find((r) => r.id === second)).toMatchObject({ status: "actioned" });
  });

  it("removes a reported meeting, and refuses to 'remove' a person", async () => {
    const m = await report(member, "meeting", meetingId, "spam");
    await resolve(operator, m, "remove");
    expect(await db.admin("select 1 from public.meetings where id = $1", [meetingId])).toHaveLength(0);

    const u = await report(member, "user", stranger);
    await expect(resolve(operator, u, "remove")).rejects.toThrow(/nothing to remove/);
    await expect(resolve(operator, u, "nonsense")).rejects.toThrow(/unknown action/);
    await resolve(operator, u, "handled");
  });

  it("removes a reported club", async () => {
    const c = await report(member, "club", clubId, "hate");
    await resolve(operator, c, "remove");
    expect(await db.admin("select 1 from public.clubs where id = $1", [clubId])).toHaveLength(0);
    expect((await inbox()).find((r) => r.id === c)).toMatchObject({ status: "actioned", content_gone: true });
  });
});
