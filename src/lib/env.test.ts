import { afterEach, describe, expect, it, vi } from "vitest";

const KEY = "sb_publishable_test_placeholder_key";

async function load(env: Record<string, string | undefined>) {
  vi.resetModules();
  for (const [name, value] of Object.entries(env)) vi.stubEnv(name, value as string);
  return (await import("./env")).publicEnv;
}

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("publicEnv", () => {
  it("reads the Supabase settings and defaults the site URL", async () => {
    const publicEnv = await load({
      NEXT_PUBLIC_SUPABASE_URL: "https://x.supabase.co",
      NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: KEY,
      NEXT_PUBLIC_SITE_URL: "",
    });
    expect(publicEnv()).toEqual({
      NEXT_PUBLIC_SUPABASE_URL: "https://x.supabase.co",
      NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: KEY,
      NEXT_PUBLIC_SITE_URL: "http://localhost:3000",
    });
  });

  it("refuses a missing URL, a short key or a bad site URL", async () => {
    for (const env of [
      { NEXT_PUBLIC_SUPABASE_URL: "", NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: KEY },
      { NEXT_PUBLIC_SUPABASE_URL: "not a url", NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: KEY },
      { NEXT_PUBLIC_SUPABASE_URL: "https://x.supabase.co", NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: "short" },
      {
        NEXT_PUBLIC_SUPABASE_URL: "https://x.supabase.co",
        NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: KEY,
        NEXT_PUBLIC_SITE_URL: "nope",
      },
    ]) {
      const publicEnv = await load({ NEXT_PUBLIC_SITE_URL: "", ...env });
      expect(() => publicEnv()).toThrow(/Missing or invalid Supabase settings/);
    }
  });
});
