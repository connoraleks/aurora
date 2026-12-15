import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { generateKeyPairSync } from "node:crypto";

vi.mock("server-only", () => ({}));

const PRIVATE_KEY = generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ format: "pem", type: "pkcs8" }).toString();
let key: Record<string, string | null>;
const upsert = vi.fn();
const rpc = vi.fn(async () => ({ data: key, error: null }));
vi.mock("@/lib/supabase/admin", () => ({
  createAdminClient: () => ({ rpc, from: () => ({ upsert: (...args: unknown[]) => (upsert(...args), { select: async () => ({ data: [{ id: "1" }], error: null }) }) }) }),
}));

const { copyTestflightFeedback, toFeedbackRow } = await import("./testflight-feedback");

beforeEach(() => {
  key = { keyId: "ABCDEFGH12", issuerId: "deade9e5-fd9f-49d3-9df2-35494fd4b14b", privateKey: PRIVATE_KEY };
  vi.stubGlobal(
    "fetch",
    vi.fn(async (url: string) =>
      Response.json(
        url.includes("Screenshot")
          ? { data: [{ id: "s1", type: "x", attributes: { comment: "Button is cut off", screenshots: [{ url: "https://a/1.png" }], deviceModel: "iPhone", osVersion: "27.1", appVersion: "1.1.0" } }] }
          : { data: [{ id: "c1", type: "x", attributes: {} }] },
      ),
    ),
  );
});
afterEach(() => {
  upsert.mockClear();
  vi.unstubAllGlobals();
});

describe("TestFlight feedback copy", () => {
  it("does nothing until the App Store Connect key has arrived", async () => {
    key = { keyId: null, issuerId: null, privateKey: null };
    expect(await copyTestflightFeedback()).toMatchObject({ configured: false, added: 0 });
    expect(upsert).not.toHaveBeenCalled();
  });

  it("copies screenshot and crash notes once each, keyed by their TestFlight id", async () => {
    const report = await copyTestflightFeedback();
    expect(report).toEqual({ configured: true, screenshots: 1, crashes: 1, added: 1, problems: [] });
    const [rows, options] = upsert.mock.calls[0] as [{ external_id: string; body: string; device: string }[], unknown];
    expect(rows.map((r) => r.external_id)).toEqual(["screenshot:s1", "crash:c1"]);
    expect(rows[0].body).toBe("Button is cut off\nScreenshot 1: https://a/1.png");
    expect(rows[0].device).toBe("iPhone, iOS 27.1");
    expect(rows[1].body).toBe("Crash: (crash report, no comment)");
    expect(options).toEqual({ onConflict: "external_id", ignoreDuplicates: true });
  });

  it("reports a failing App Store Connect without a tester's words", async () => {
    vi.mocked(fetch).mockImplementation(async () => new Response("no", { status: 401 }));
    const report = await copyTestflightFeedback();
    expect(report.problems[0]).toMatch(/HTTP 401/);
    expect(upsert).not.toHaveBeenCalled();
  });

  it("keeps a long note within the inbox's limit", () => {
    expect(toFeedbackRow({ id: "x", type: "t", attributes: { comment: "a".repeat(5000) } }, "screenshot").body).toHaveLength(2000);
  });
});
