import { afterEach, describe, expect, it, vi } from "vitest";
import type { PushMessage, PushResult } from "./apns";
import type { EmailMessage, EmailResult } from "./email";

vi.mock("server-only", () => ({}));

type Rows = Record<string, unknown>[];
let batches: Rows[] = [];
const retried: unknown[] = [];
const removedTokens: string[][] = [];
const rpc = vi.fn(async (fn: string, args?: { p_items?: unknown[] }) => {
  if (fn === "claim_notification_deliveries") return { data: batches.shift() ?? [], error: null };
  if (fn === "retry_notification_deliveries") {
    retried.push(...(args?.p_items ?? []));
    return { data: args?.p_items?.length ?? 0, error: null };
  }
  return { data: 0, error: null };
});
const from = () => ({
  delete: () => ({
    in: async (_column: string, tokens: string[]) => {
      removedTokens.push(tokens);
      return { error: null };
    },
  }),
});
vi.mock("@/lib/supabase/admin", () => ({ createAdminClient: () => ({ rpc, from }) }));

let pushResult: (m: PushMessage) => PushResult = () => "sent";
const pushed: PushMessage[] = [];
vi.mock("./apns", () => ({
  apnsConfig: () => ({ pem: "", keyId: "k", teamId: "t", topic: "x" }),
  sendPushes: async (_cfg: unknown, messages: PushMessage[]) => {
    pushed.push(...messages);
    return messages.map((m) => pushResult(m));
  },
}));

let emailResult: (m: EmailMessage) => EmailResult = () => "sent";
const emailed: EmailMessage[] = [];
vi.mock("./email", () => ({
  emailConfigured: () => true,
  sendEmail: async (m: EmailMessage) => {
    emailed.push(m);
    return emailResult(m);
  },
}));

const { deliverPending } = await import("./deliver");

const PHONE = "a".repeat(64);
const TABLET = "b".repeat(64);

/** A friend request: pushed and emailed by default. */
function claimed(id: string, extra: Record<string, unknown> = {}, notification: Record<string, unknown> = {}) {
  return {
    notification: {
      id,
      user_id: "u1",
      kind: "friend_request",
      actor_id: "u2",
      club_id: null,
      subject_id: null,
      group_key: null,
      data: { actor_name: "Ada", username: "ada", count: 1 },
      created_at: "2026-12-15T12:00:00Z",
      updated_at: "2026-12-15T12:00:00Z",
      read_at: null,
      ...notification,
    },
    email: "reader@example.com",
    settings: { notify: {}, time_zone: "UTC" },
    filter_profanity: true,
    unread: 1,
    devices: [
      { token: PHONE, environment: "production" },
      { token: TABLET, environment: "production" },
    ],
    retry: null,
    ...extra,
  };
}

afterEach(() => {
  batches = [];
  retried.length = 0;
  removedTokens.length = 0;
  pushed.length = 0;
  emailed.length = 0;
  pushResult = () => "sent";
  emailResult = () => "sent";
  rpc.mockClear();
});

describe("deliverPending", () => {
  it("sends each push and email once and asks for no retry when everything arrives", async () => {
    batches = [[claimed("n1")]];
    const report = await deliverPending();
    expect(report).toMatchObject({ claimed: 1, pushed: 2, emailed: 1, retrying: 0 });
    expect(retried).toEqual([]);
  });

  it("hands back only what failed: the one phone, not the email that arrived", async () => {
    batches = [[claimed("n1"), claimed("n2")]];
    pushResult = (m) => (m.data.notification_id === "n1" && m.token === TABLET ? "failed" : "sent");
    const report = await deliverPending();
    expect(retried).toEqual([{ id: "n1", email: false, push: [TABLET] }]);
    expect(report).toMatchObject({ pushed: 3, emailed: 2, retrying: 1 });
  });

  it("hands back a failed email on its own", async () => {
    batches = [[claimed("n1")]];
    emailResult = () => "failed";
    await deliverPending();
    expect(retried).toEqual([{ id: "n1", email: true, push: [] }]);
  });

  it("doesn't retry what will never be accepted, and forgets phones that are gone", async () => {
    batches = [[claimed("n1")]];
    pushResult = (m) => (m.token === PHONE ? "gone" : "rejected");
    emailResult = () => "rejected";
    const report = await deliverPending();
    expect(retried).toEqual([]);
    expect(removedTokens).toEqual([[PHONE]]);
    expect(report).toMatchObject({ pushed: 0, emailed: 0, retrying: 0 });
  });

  it("on a retry sends only what is still owed", async () => {
    batches = [[claimed("n1", { retry: { attempts: 1, email: false, push: [TABLET] } })]];
    await deliverPending();
    expect(pushed.map((m) => m.token)).toEqual([TABLET]);
    expect(emailed).toEqual([]);

    batches = [[claimed("n2", { retry: { attempts: 2, email: true, push: [] } })]];
    pushed.length = 0;
    await deliverPending();
    expect(pushed).toEqual([]);
    expect(emailed).toHaveLength(1);
  });

  it("drops a retry for something already read in the app", async () => {
    batches = [[claimed("n1", { retry: { attempts: 1, email: true, push: [PHONE] } }, { read_at: "2026-12-15T12:05:00Z" })]];
    const report = await deliverPending();
    expect(pushed).toEqual([]);
    expect(emailed).toEqual([]);
    expect(report.retrying).toBe(0);
  });
});
