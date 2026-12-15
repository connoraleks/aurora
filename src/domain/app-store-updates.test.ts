import { existsSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  compareVersions,
  parseEvents,
  plan,
  releaseMessage,
  reviewMessage,
  testflightMessage,
  trimNotes,
} from "../../scripts/lib/app-store-updates.mjs";
import { APP_STORE_ID, APP_STORE_URL } from "./site";
import * as script from "../../scripts/lib/app-store-updates.mjs";

// scripts/app-store-updates.mjs posts to the club's Discord channel when the App Store changes.
// These check the deciding part: what gets posted, and that old news never does.

const live = (version: string, notes = "Faster search.") => ({ version, notes, url: APP_STORE_URL, icon: "" });
const build = (n: number, state = "IN_BETA_TESTING", version = "1.1.0") => ({ version, build: n, state, notes: "Try quotes." });
const ALL = ["release", "testflight", "review"];

describe("App Store updates for Discord", () => {
  it("points at the same app as the website", () => {
    expect(script.APP_STORE_ID).toBe(APP_STORE_ID);
    expect(script.APP_STORE_URL).toBe(APP_STORE_URL);
  });

  it("compares version numbers by their parts, not as text", () => {
    expect(compareVersions("1.10.0", "1.9.0")).toBeGreaterThan(0);
    expect(compareVersions("1.1", "1.1.0")).toBe(0);
    expect(compareVersions("1.0.9", "1.1.0")).toBeLessThan(0);
  });

  it("reads the list of things to post, ignoring words it doesn't know", () => {
    expect(parseEvents("release, TestFlight")).toEqual(["release", "testflight"]);
    expect(parseEvents("release,release,party")).toEqual(["release"]);
    expect(parseEvents(undefined)).toEqual(["release"]);
  });

  it("stays quiet the first time, and remembers what is already out", () => {
    const first = plan({}, { release: live("1.0.0"), builds: [build(11), build(10)], reviews: [{ version: "1.1.0", status: "IN_REVIEW" }] }, ALL);
    expect(first.posts).toEqual([]);
    expect(first.state).toEqual({ release: "1.0.0", testflight: 11, review: { "1.1.0": "IN_REVIEW" } });
  });

  it("posts a new version once", () => {
    const state = { release: "1.0.0" };
    const { posts, state: kept } = plan(state, { release: live("1.1.0") }, ["release"]);
    expect(posts.map((p) => p.summary)).toEqual(["release 1.1.0"]);
    // Remembered only once the post went out, so a failed post is tried again.
    expect(kept).toEqual({ release: "1.0.0" });
    const after = posts[0].remember(kept);
    expect(after).toEqual({ release: "1.1.0" });
    expect(plan(after, { release: live("1.1.0") }, ["release"]).posts).toEqual([]);
  });

  it("ignores Apple's cache serving an older version again", () => {
    expect(plan({ release: "1.1.0" }, { release: live("1.0.0") }, ["release"]).posts).toEqual([]);
  });

  it("posts only the newest TestFlight build testers can install", () => {
    const builds = [build(14, "WAITING_FOR_BETA_REVIEW"), build(13), build(12), build(11)];
    const { posts } = plan({ testflight: 11 }, { builds }, ["testflight"]);
    expect(posts.map((p) => p.summary)).toEqual(["testflight 1.1.0 (13)"]);
    expect(posts[0].remember({ testflight: 11 })).toEqual({ testflight: 13 });
  });

  it("says nothing about a build that is still waiting for beta review", () => {
    const { posts, state } = plan({ testflight: 11 }, { builds: [build(12, "WAITING_FOR_BETA_REVIEW"), build(11)] }, ["testflight"]);
    expect(posts).toEqual([]);
    expect(state.testflight).toBe(11);
  });

  it("leaves a part alone when it couldn't be read or wasn't asked for", () => {
    const state = { release: "1.0.0", testflight: 11 };
    expect(plan(state, {}, ALL)).toEqual({ state, posts: [] });
    expect(plan(state, { release: live("1.1.0"), builds: [build(12)] }, ["testflight"]).posts.map((p) => p.summary)).toEqual([
      "testflight 1.1.0 (12)",
    ]);
  });

  it("posts review status changes, but not going live (the release post covers that)", () => {
    const state = { review: { "1.1.0": "WAITING_FOR_REVIEW" } };
    const inReview = plan(state, { reviews: [{ version: "1.1.0", status: "IN_REVIEW" }] }, ["review"]);
    expect(inReview.posts.map((p) => p.summary)).toEqual(["review 1.1.0 IN_REVIEW"]);
    expect(inReview.posts[0].message.content).toBe("Book Worms 1.1.0 is in review with Apple.");

    const wentLive = plan(state, { reviews: [{ version: "1.1.0", status: "READY_FOR_DISTRIBUTION" }] }, ["review"]);
    expect(wentLive.posts).toEqual([]);
    expect(wentLive.state.review).toEqual({ "1.1.0": "READY_FOR_DISTRIBUTION" });
    expect(reviewMessage({ version: "1.2.0", status: "PREPARE_FOR_SUBMISSION" })).toBeNull();
  });

  it("writes posts that can't ping the whole server", () => {
    const messages = [
      releaseMessage(live("1.1.0", "@everyone new things")),
      testflightMessage(build(12)),
      reviewMessage({ version: "1.1.0", status: "REJECTED" }),
    ];
    for (const message of messages) {
      expect(message?.allowed_mentions).toEqual({ parse: [] });
      expect(message?.username).toBe("Book Worms");
    }
  });

  it("puts the What's New text and the store link in the release post", () => {
    const message = releaseMessage(live("1.1.0", "Save quotes.\nArrange your Library."));
    expect(message.content).toContain("Book Worms 1.1.0 is out on the App Store.");
    expect(message.embeds[0]).toMatchObject({ title: "What's new in 1.1.0", url: APP_STORE_URL, description: "Save quotes.\nArrange your Library." });
    // A first version has no What's New text: still a link, no empty box.
    expect(releaseMessage(live("1.0.0", "")).embeds[0]).not.toHaveProperty("description");
  });

  it("gives every post the app icon, and release posts the share card", () => {
    const storeIcon = "https://is1-ssl.mzstatic.com/image/thumb/icon/512x512bb.jpg";
    const release = { ...live("1.1.0"), icon: storeIcon };
    const { posts } = plan({ release: "1.0.0", testflight: 11 }, { release, builds: [build(12)] }, ALL);
    expect(posts.map((p) => p.message.avatar_url)).toEqual([storeIcon, storeIcon]);
    expect(posts[0].message.embeds[0].image).toEqual({ url: script.SHARE_CARD_URL });
    expect(posts[1].message.embeds[0].thumbnail).toEqual({ url: storeIcon });
    // The App Store couldn't be read: the icon comes from the repository instead.
    const alone = plan({ testflight: 11 }, { builds: [build(12)] }, ["testflight"]).posts[0].message;
    expect(alone.avatar_url).toBe(script.FALLBACK_ICON_URL);
    expect(script.testMessage().avatar_url).toBe(script.FALLBACK_ICON_URL);
  });

  it("points its pictures at files that exist", () => {
    // The share card is the website's link-preview image; the icon is the iPhone app's.
    expect(existsSync(join(process.cwd(), "src/app", new URL(script.SHARE_CARD_URL).pathname))).toBe(true);
    const iconPath = new URL(script.FALLBACK_ICON_URL).pathname.split("/main/")[1];
    expect(existsSync(join(process.cwd(), iconPath))).toBe(true);
  });

  it("puts What to Test in the TestFlight post, and keeps long notes inside Discord's limit", () => {
    expect(testflightMessage(build(12)).embeds[0]).toMatchObject({ title: "What to test", description: "Try quotes." });
    expect(testflightMessage({ ...build(12), notes: "" }).embeds).toEqual([]);
    const long = trimNotes("a".repeat(5000));
    expect(long.length).toBeLessThanOrEqual(1801);
    expect(long.endsWith("…")).toBe(true);
  });
});
