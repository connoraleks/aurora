import { describe, expect, it } from "vitest";
import type { AppFeature } from "./app-features";
import { releasesForAndroid } from "./whats-new-android";
import type { WhatsNewItem, WhatsNewRelease } from "./whats-new";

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
