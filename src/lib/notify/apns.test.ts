import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

const { pushFailure } = await import("./apns");

describe("pushFailure", () => {
  it("retries when APNs didn't answer, is busy or down, or refused our key", () => {
    for (const status of [0, 403, 429, 500, 503]) expect(pushFailure(status)).toBe("failed");
  });

  it("doesn't retry a message APNs will never take", () => {
    for (const status of [400, 404, 405, 413]) expect(pushFailure(status)).toBe("rejected");
  });

  it("doesn't retry a phone our key can't reach (a dev build, with a Production-only key)", () => {
    expect(pushFailure(403, "BadEnvironmentKeyInToken")).toBe("rejected");
    // Other refusals of the key (expired or bad token) may pass, so those are still retried.
    expect(pushFailure(403, "ExpiredProviderToken")).toBe("failed");
  });
});
