import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/supabase/server", () => ({ getViewer: async () => null }));

const { hashUser } = await import("./usage-stats");

describe("usage stats hash", () => {
  it("matches the iPhone app (ios/AuroraTests/FeedbackUsageTests.swift)", () => {
    expect(hashUser("6f1c2a3e-1111-4a2b-9c3d-123456789abc")).toBe("889326ef650b45c84d253a9278aad577bd28ed8ec8a33523aedf631ce39a7837");
  });
});
