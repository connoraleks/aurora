import { afterEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

const DB_SECRET = "d".repeat(64);
const rpc = vi.fn(async (_fn: string, args: { p_secret: string }) => ({ data: args.p_secret === DB_SECRET, error: null }));
let haveAdmin = true;
vi.mock("@/lib/supabase/admin", () => ({ createAdminClient: () => (haveAdmin ? { rpc } : null) }));

const { isSiteJob, siteJob } = await import("./job-auth");

const call = (authorization?: string) =>
  isSiteJob(new Request("https://bookworms.live/api/v1/notifications/deliver", { method: "POST", headers: authorization ? { authorization } : {} }));

afterEach(() => {
  rpc.mockClear();
  haveAdmin = true;
  vi.unstubAllEnvs();
});

describe("isSiteJob", () => {
  it("turns away callers with no secret without asking the database", async () => {
    expect(await call()).toBe(false);
    expect(await call("")).toBe(false);
    expect(await call("Bearer ")).toBe(false);
    expect(await call("Bearer short")).toBe(false);
    expect(await call(`Basic ${DB_SECRET}`)).toBe(false);
    expect(await call(`Bearer ${"x".repeat(500)}`)).toBe(false);
    expect(rpc).not.toHaveBeenCalled();
  });

  it("lets the database in with its secret, and nobody with another", async () => {
    expect(await call(`Bearer ${DB_SECRET}`)).toBe(true);
    expect(rpc).toHaveBeenCalledWith("is_job_secret", { p_secret: DB_SECRET });
    expect(await call(`Bearer ${"e".repeat(64)}`)).toBe(false);
  });

  it("lets Vercel Cron in when CRON_SECRET is set, and never treats an unset one as a match", async () => {
    vi.stubEnv("CRON_SECRET", "a-cron-secret-of-some-length");
    expect(await call("Bearer a-cron-secret-of-some-length")).toBe(true);
    expect(rpc).not.toHaveBeenCalled();
    expect(await call("Bearer a-cron-secret-of-some-lengtX")).toBe(false);

    vi.stubEnv("CRON_SECRET", "");
    expect(await call("Bearer a-cron-secret-of-some-length")).toBe(false);
  });

  it("says no when the database can't be asked", async () => {
    haveAdmin = false;
    expect(await call(`Bearer ${DB_SECRET}`)).toBe(false);
    haveAdmin = true;
    rpc.mockResolvedValueOnce({ data: null, error: { message: "down" } } as never);
    vi.spyOn(console, "error").mockImplementation(() => {});
    expect(await call(`Bearer ${DB_SECRET}`)).toBe(false);
  });
});

describe("siteJob", () => {
  const ask = (route: (request: Request) => Promise<Response>, secret: string) =>
    route(new Request("https://bookworms.live/api/v1/books/covers/catch-up", { method: "POST", headers: { authorization: `Bearer ${secret}` } }));

  it("doesn't start the work for anyone else", async () => {
    const work = vi.fn(async () => ({ configured: true }));
    expect((await ask(siteJob(work), "e".repeat(64))).status).toBe(401);
    expect(work).not.toHaveBeenCalled();
  });

  it("answers with the job's report, and 503 when there is no key to do it with", async () => {
    const done = await ask(siteJob(async () => ({ configured: true, checked: 3 })), DB_SECRET);
    expect([done.status, await done.json()]).toEqual([200, { configured: true, checked: 3 }]);
    expect((await ask(siteJob(async () => ({ configured: false })), DB_SECRET)).status).toBe(503);
  });
});
