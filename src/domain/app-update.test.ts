import { describe, expect, it } from "vitest";
import { compareVersions } from "./app-store-updates.mjs";
import { ANDROID_URL, APP_FEATURES, IOS_APP_STORE_URL, IOS_TESTFLIGHT_URL, NEWEST_ANDROID_VERSION, OLDEST_ANDROID_VERSION, OLDEST_IOS_VERSION, versionInfoFrom, webUpdateReady } from "./app-update";

describe("versionInfoFrom", () => {
  it("reads the announced App Store version and TestFlight build", () => {
    expect(versionInfoFrom({ release: "1.1.0", testflight: 15, review: { "1.1.0": "IN_REVIEW" } }, "abc123")).toEqual({
      ios: { version: "1.1.0", oldest: OLDEST_IOS_VERSION, testflightBuild: 15, appStoreUrl: IOS_APP_STORE_URL, testflightUrl: IOS_TESTFLIGHT_URL },
      android: { version: NEWEST_ANDROID_VERSION, oldest: OLDEST_ANDROID_VERSION, url: ANDROID_URL },
      web: "abc123",
      features: APP_FEATURES,
    });
  });

  it("always says whether Listening is on, even when the versions are unknown", () => {
    // The iPhone app reads `features.listening` as a true or false; a missing one keeps its last answer.
    expect(typeof versionInfoFrom(null, undefined).features.listening).toBe("boolean");
  });

  it("says nothing it can't vouch for", () => {
    for (const state of [null, undefined, "x", [], {}, { release: "soon", testflight: "15" }, { release: 2, testflight: 0 }]) {
      const info = versionInfoFrom(state, undefined);
      expect(info.ios.version).toBeNull();
      expect(info.ios.testflightBuild).toBeNull();
      expect(info.web).toBeNull();
    }
    expect(versionInfoFrom({}, "  ").web).toBeNull();
  });

  it("never asks Android to update to something older than what still works", () => {
    if (NEWEST_ANDROID_VERSION !== null) expect(compareVersions(NEWEST_ANDROID_VERSION, OLDEST_ANDROID_VERSION)).toBeGreaterThanOrEqual(0);
    expect(ANDROID_URL).toBe("https://play.google.com/store/apps/details?id=live.bookworms.app");
  });

  it("links to the App Store listing and the TestFlight app", () => {
    expect(IOS_APP_STORE_URL).toBe("https://apps.apple.com/app/id6845326440");
    expect(IOS_TESTFLIGHT_URL).toBe("itms-beta://beta.itunes.apple.com/v1/app/6845326440");
  });
});

describe("webUpdateReady", () => {
  it("offers a reload only when both builds are known and differ", () => {
    expect(webUpdateReady("aaa", "bbb")).toBe(true);
    expect(webUpdateReady("aaa", "aaa")).toBe(false);
    expect(webUpdateReady("", "bbb")).toBe(false);
    expect(webUpdateReady(undefined, "bbb")).toBe(false);
    expect(webUpdateReady("aaa", null)).toBe(false);
  });
});
