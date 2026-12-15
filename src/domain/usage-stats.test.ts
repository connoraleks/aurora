import { describe, expect, it } from "vitest";
import { buildSignal, screenName } from "./usage-stats";

describe("usage stats", () => {
  it("names screens without ids, usernames or codes", () => {
    expect(screenName("/home")).toBe("Home");
    expect(screenName("/books/6f1c2a3e-1111-4a2b-9c3d-123456789abc")).toBe("Book");
    expect(screenName("/clubs/6f1c2a3e-1111-4a2b-9c3d-123456789abc/books/6f1c2a3e-2222-4a2b-9c3d-123456789abc")).toBe(
      "Club discussion",
    );
    expect(screenName("/people/connor")).toBe("Profile");
    expect(screenName("/profile/customize")).toBe("Customize page");
    expect(screenName("/join/ABCD-1234")).toBe("Join a club");
    expect(screenName("/shelf?q=dune&status=reading")).toBe("Library");
    expect(screenName("/acknowledgements")).toBe("Acknowledgements");
    expect(screenName("/something-new")).toBe("Other");
  });

  it("builds a signal with the platform and nothing personal", () => {
    const s = buildSignal({ appID: "APP", clientUser: "hash", type: "Progress.logged", platform: "web", testMode: true, payload: { "Progress.format": "audiobook" } });
    expect(s).toEqual({
      appID: "APP",
      clientUser: "hash",
      type: "Progress.logged",
      isTestMode: true,
      payload: { "BookWorms.platform": "web", "Progress.format": "audiobook" },
    });
  });
});
