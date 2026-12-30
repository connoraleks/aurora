import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let operator: string;
let reader: string;
let other: string;

const send = (user: string, body: string, platform = "ios") =>
  db.as(user, (q) =>
    q("insert into public.feedback (body, platform, screen, app_version) values ($1, $2, 'Library', '1.1.0 (11)')", [body, platform]),
  );

interface Row {
  id: string;
  body: string;
  platform: string;
  sender_name: string | null;
  handled_at: string | null;
}

beforeAll(async () => {
  db = await createTestDb();
  operator = await db.createUser("fb-op@example.com", { full_name: "Opal Operator" });
  await db.admin("insert into app.operators (user_id) values ($1)", [operator]);
  reader = await db.createUser("fb-reader@example.com", { full_name: "Rae Reader" });
  other = await db.createUser("fb-other@example.com");
});

afterAll(async () => {
  await db?.close();
});

describe("in-app feedback", () => {
  it("lets a signed-in reader send a note, and tells operators once for unread notes", async () => {
    await send(reader, "The log button is hard to find");
    await send(other, "Love the page curl", "web");
    const notes = await db.admin<{ kind: string; data: { count: number; snippet: string } }>(
      "select kind, data from public.notifications where user_id = $1 and kind = 'feedback'",
      [operator],
    );
    expect(notes).toHaveLength(1);
    expect(notes[0].data.count).toBe(2);
  });

  it("takes one from each app, and the website", async () => {
    await send(reader, "The gear is easy to find", "android");
    const notes = await db.as(operator, (q) => q<Row>("select * from public.operator_feedback()"));
    expect(notes.find((n) => n.body === "The gear is easy to find")?.platform).toBe("android");
  });

  it("keeps notes private: readers can't read them back, even their own", async () => {
    await expect(db.as(reader, (q) => q("select * from public.feedback"))).rejects.toThrow();
    await expect(db.as(reader, (q) => q("select * from public.operator_feedback()"))).rejects.toThrow(/operators only/);
  });

  it("won't take a note sent as someone else, or an empty one", async () => {
    await expect(
      db.as(reader, (q) => q("insert into public.feedback (user_id, body, platform) values ($1, 'hi', 'web')", [other])),
    ).rejects.toThrow();
    await expect(send(reader, "   ")).rejects.toThrow();
    await expect(db.as(reader, (q) => q("insert into public.feedback (body, platform) values ('hi', 'windows')"))).rejects.toThrow();
    // Only the TestFlight copier (service role) sets the source.
    await expect(
      db.as(reader, (q) => q("insert into public.feedback (body, platform, source, external_id) values ('hi', 'ios', 'testflight', 'x')")),
    ).rejects.toThrow();
  });

  it("takes TestFlight notes from the copier once each", async () => {
    const copy = () =>
      db.admin(
        "insert into public.feedback (body, platform, source, external_id, app_version) values ('Crash on open', 'ios', 'testflight', 'tf-1', '1.1.0 (10)') on conflict (external_id) do nothing",
      );
    await copy();
    await copy();
    const rows = await db.as(operator, (q) => q<Row & { source: string }>("select * from public.operator_feedback() where source = 'testflight'"));
    expect(rows).toHaveLength(1);
    await db.admin("delete from public.feedback where external_id = 'tf-1'");
  });

  it("shows operators every note with who sent it, and lets them mark it handled", async () => {
    const rows = await db.as(operator, (q) => q<Row>("select * from public.operator_feedback()"));
    expect(rows.map((r) => r.body).sort()).toEqual(["Love the page curl", "The gear is easy to find", "The log button is hard to find"]);
    expect(rows.find((r) => r.body.startsWith("The log"))?.sender_name).toBe("Rae Reader");

    const id = rows[0].id;
    await db.as(operator, (q) => q("select public.operator_mark_feedback($1, true)", [id]));
    const after = await db.as(operator, (q) => q<Row>("select * from public.operator_feedback()"));
    expect(after.find((r) => r.id === id)?.handled_at).not.toBeNull();
    // Unhandled notes come first.
    expect(after[0].handled_at).toBeNull();

    await expect(db.as(reader, (q) => q("select public.operator_mark_feedback($1, true)", [id]))).rejects.toThrow(/operators only/);
  });
});
