import { afterEach, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/env", () => ({
  publicEnv: () => ({
    NEXT_PUBLIC_SUPABASE_URL: "https://example.supabase.co",
    NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: "sb_publishable_test",
  }),
}));

const KEY = { kty: "EC", kid: "k1", alg: "ES256", crv: "P-256", x: "x", y: "y" };

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
  vi.resetModules();
});

it("keeps the keys in memory for 10 minutes, then reads them again", async () => {
  vi.useFakeTimers({ toFake: ["Date"] });
  const fetchMock = vi.fn(async () => Response.json({ keys: [KEY] }));
  vi.stubGlobal("fetch", fetchMock);
  const { claimsOptions } = await import("./jwks");

  expect(await claimsOptions()).toEqual({ jwks: { keys: [KEY] } });
  expect(await claimsOptions()).toEqual({ jwks: { keys: [KEY] } });
  expect(fetchMock).toHaveBeenCalledTimes(1);

  vi.advanceTimersByTime(10 * 60 * 1000 + 1);
  await claimsOptions();
  expect(fetchMock).toHaveBeenCalledTimes(2);
});

it("remembers nothing when the keys can't be read", async () => {
  const fetchMock = vi.fn(async () => new Response("nope", { status: 503 }));
  vi.stubGlobal("fetch", fetchMock);
  const { claimsOptions } = await import("./jwks");

  expect(await claimsOptions()).toEqual({});
  expect(await claimsOptions()).toEqual({});
  expect(fetchMock).toHaveBeenCalledTimes(2);
});
