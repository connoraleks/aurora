import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

const WEBHOOK = "https://discord.com/api/webhooks/1/token";
let settings: Record<string, unknown>;
const rpc = vi.fn(async (fn: string) => (fn === "store_updates_settings" ? { data: settings, error: null } : { data: null, error: null }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminClient: () => ({ rpc }) }));

const { runStoreUpdates } = await import("./store-updates");

let posts: unknown[];
let live: string;

beforeEach(() => {
  posts = [];
  live = "1.0.0";
  settings = { webhook: WEBHOOK, ascKeyId: null, ascIssuerId: null, ascPrivateKey: null, events: "release", state: { release: "1.0.0" } };
  vi.stubGlobal(
    "fetch",
    vi.fn(async (url: string, init?: RequestInit) => {
      if (url.startsWith("https://itunes.apple.com/lookup")) {
        return Response.json({ results: [{ version: live, releaseNotes: "Notes", trackViewUrl: "https://apps.apple.com/app/id1" }] });
      }
      if (url.startsWith(WEBHOOK)) {
        posts.push(JSON.parse(String(init?.body)));
        return Response.json({ id: "1" });
      }
      return new Response("not found", { status: 404 });
    }),
  );
});
afterEach(() => {
  rpc.mockClear();
  vi.unstubAllGlobals();
});

describe("runStoreUpdates", () => {
  it("says it isn't set up until the webhook has arrived", async () => {
    settings.webhook = null;
    expect(await runStoreUpdates("check")).toMatchObject({ configured: false, posted: [] });
    expect(posts).toHaveLength(0);
  });

  it("posts nothing and saves nothing when nothing is new", async () => {
    expect(await runStoreUpdates("check")).toMatchObject({ configured: true, live: "1.0.0", posted: [] });
    expect(posts).toHaveLength(0);
    expect(rpc).not.toHaveBeenCalledWith("save_store_updates_state", expect.anything());
  });

  it("posts a new version once and remembers it", async () => {
    live = "1.1.0";
    expect(await runStoreUpdates("check")).toMatchObject({ posted: ["release 1.1.0"], problems: [] });
    expect(posts).toHaveLength(1);
    expect(rpc).toHaveBeenCalledWith("save_store_updates_state", { p_state: { release: "1.1.0" } });
  });

  it("only reports in a dry run", async () => {
    live = "1.1.0";
    expect(await runStoreUpdates("dry-run")).toMatchObject({ wouldPost: ["release 1.1.0"], posted: [] });
    expect(posts).toHaveLength(0);
    expect(rpc).not.toHaveBeenCalledWith("save_store_updates_state", expect.anything());
  });

  it("doesn't remember a post Discord refused, so the next run tries again", async () => {
    live = "1.1.0";
    vi.mocked(fetch).mockImplementation(async (url) =>
      String(url).startsWith(WEBHOOK)
        ? new Response("no", { status: 403 })
        : Response.json({ results: [{ version: live, releaseNotes: "", trackViewUrl: "https://apps.apple.com/app/id1" }] }),
    );
    const report = await runStoreUpdates("check");
    expect(report.posted).toEqual([]);
    expect(report.problems).toEqual(["release 1.1.0: Discord said HTTP 403"]);
    expect(rpc).not.toHaveBeenCalledWith("save_store_updates_state", expect.anything());
  });

  it("never puts the webhook in its report", async () => {
    vi.mocked(fetch).mockImplementation(async () => new Response("down", { status: 500 }));
    live = "1.1.0";
    const report = await runStoreUpdates("check");
    expect(JSON.stringify(report)).not.toContain("webhooks");
  });
});
