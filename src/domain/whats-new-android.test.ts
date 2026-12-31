import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import type { AppFeature } from "./app-features";
import { releasesForAndroid } from "./whats-new-android";
import { WHATS_NEW } from "./whats-new-list";
import { WHATS_NEW_ICONS, WHATS_NEW_TARGETS, type WhatsNewItem, type WhatsNewRelease } from "./whats-new";

const feature = (id: string, android: boolean): AppFeature => ({ id, name: id, area: "Library", stage: "books", android });
const features = [feature("stacks", true), feature("tags", true), feature("league", false)];
const item = (title: string, named?: string | string[], platforms?: ("web" | "ios")[]): WhatsNewItem => ({ title, how: "How.", icon: "book", feature: named, platforms });
const release = (id: string, ...items: WhatsNewItem[]): WhatsNewRelease => ({ id, liveAt: `${id}T12:00:00Z`, items });
const titles = (...releases: WhatsNewRelease[]) => releasesForAndroid(releases, features).map((r) => [r.id, ...r.items.map((i) => i.title)]);

describe("releasesForAndroid", () => {
  it("tells what Android has, newest first", () => {
    expect(titles(release("2026-12-20", item("Stacks", "stacks")), release("2026-12-21", item("Tags", ["tags", "stacks"])))).toEqual([
      ["2026-12-21", "Tags"],
      ["2026-12-20", "Stacks"],
    ]);
  });
  it("waits with what needs something Android doesn't have yet", () => {
    expect(titles(release("2026-12-20", item("Stacks", "stacks"), item("League", "league"), item("Both", ["stacks", "league"]), item("Unknown", "nothing")))).toEqual([["2026-12-20", "Stacks"]]);
  });
  it("leaves out what names no feature, because it was there from Android's first day or never will be", () => {
    expect(titles(release("2026-12-20", item("Old"), item("Empty", [])))).toEqual([]);
  });
  it("leaves out what is only on the website, and keeps what is only in the apps", () => {
    expect(titles(release("2026-12-20", item("Site", "stacks", ["web"]), item("App", "stacks", ["ios"])))).toEqual([["2026-12-20", "App"]]);
  });
});

describe("the Android app's own What's new", () => {
  it("sends nobody to the iPhone app", () => {
    const words = releasesForAndroid(WHATS_NEW).flatMap((r) => r.items.map((i) => `${i.title} ${i.how}`));
    expect(words.length).toBeGreaterThan(0);
    expect(words.filter((said) => /iPhone|iPad|Apple/.test(said))).toEqual([]);
  });
  const code = (file: string) => readFileSync(`android/app/src/main/kotlin/live/bookworms/app/news/${file}.kt`, "utf8");

  it("has a way to every place a button leads to, but for those it doesn't have yet", () => {
    const missing = WHATS_NEW_TARGETS.filter((to) => !code("WhatsNewPage").includes(`"${to}" ->`));
    // Take one off this list with the part of the app that brings it.
    expect(missing).toEqual(["clubs", "friends", "messages", "league", "make-it-yours"]);
  });
  it("draws every icon", () => {
    // What it doesn't know is drawn as a star.
    expect(WHATS_NEW_ICONS.filter((icon) => icon !== "star" && !code("WhatsNewSheet").includes(`"${icon}" ->`))).toEqual([]);
  });
});
