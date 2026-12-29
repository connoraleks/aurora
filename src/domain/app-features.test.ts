import { describe, expect, it } from "vitest";
import { ANDROID_PUBLIC, APP_FEATURES, type AppFeature, FEATURE_STAGES, missingOnAndroid, outOfOrder, unnamedNews, WEBSITE_ONLY_SCREENS } from "./app-features";
import { SCREENS } from "./usage-stats";
import { WHATS_NEW } from "./whats-new-list";

/**
 * Keeps the list of features honest. When this fails on your change:
 *   - a new screen: add the feature it belongs to, or list it as website only;
 *   - a new What's new entry: give it `feature`, the id (or ids) of what it is about, and add
 *     that feature to src/domain/app-features.ts when it's new;
 *   - Android is public and a feature is missing there: build it for Android too.
 */

const made = (id: string, over: Partial<AppFeature> = {}): AppFeature => ({ id, name: `Do ${id}`, area: "Books", stage: "base", android: false, ...over });

describe("the list of features", () => {
  it("names each thing once, in one plain line", () => {
    const ids = APP_FEATURES.map((f) => f.id);
    expect(ids.filter((id, i) => ids.indexOf(id) !== i)).toEqual([]);
    const names = APP_FEATURES.map((f) => f.name.toLowerCase());
    expect(names.filter((name, i) => names.indexOf(name) !== i)).toEqual([]);
    for (const f of APP_FEATURES) {
      expect(f.id, f.id).toMatch(/^[a-z0-9]+(-[a-z0-9]+)*$/);
      expect(f.name, f.id).toMatch(/^[A-Z].{8,}[^.]$/);
      if (f.instead !== undefined) expect(f.instead.length, f.id).toBeGreaterThan(10);
    }
  });

  it("covers every screen, or says the website alone has it", () => {
    const covered = new Set(APP_FEATURES.flatMap((f) => f.screens ?? []));
    const websiteOnly = new Set(WEBSITE_ONLY_SCREENS);
    expect(SCREENS.filter((s) => !covered.has(s) && !websiteOnly.has(s)), "screens no feature has").toEqual([]);
    expect(SCREENS.filter((s) => covered.has(s) && websiteOnly.has(s)), "screens listed both ways").toEqual([]);
  });

  it("has something in every stage before the release", () => {
    for (const stage of FEATURE_STAGES) if (stage !== "release") expect(APP_FEATURES.filter((f) => f.stage === stage).length, stage).toBeGreaterThan(0);
  });

  it("every What's new entry from here on names its feature", () => {
    expect(unnamedNews(WHATS_NEW, APP_FEATURES)).toEqual([]);
  });

  it("notices an entry with no feature or an unknown one, on iPhone only, and leaves old ones be", () => {
    const item = (title: string, feature?: string | string[], platforms?: ("web" | "ios")[]) => ({ title, how: "How.", icon: "book" as const, feature, platforms });
    const release = (id: string, ...items: ReturnType<typeof item>[]) => ({ id, liveAt: "2026-12-29T00:00:00Z", items });
    const news = [
      release("2026-12-29", item("None"), item("Unknown", ["one", "two"]), item("Known", "one"), item("Web", undefined, ["web"])),
      release("2026-12-28e", item("Old")),
    ];
    expect(unnamedNews(news, [made("one")])).toEqual(["2026-12-29 None", "2026-12-29 Unknown: two"]);
  });

  it("Android finishes one stage before it claims anything from the next", () => {
    expect(outOfOrder(APP_FEATURES)).toEqual([]);
    expect(outOfOrder([made("a", { android: true }), made("b"), made("c", { stage: "people", android: true })])).toEqual(["c"]);
    expect(outOfOrder([made("a", { android: true }), made("c", { stage: "books", android: true })])).toEqual([]);
  });

  it("once Android is public it can't be missing anything", () => {
    expect(missingOnAndroid([made("a"), made("b", { android: true })], false)).toEqual([]);
    expect(missingOnAndroid([made("a"), made("b", { android: true })], true)).toEqual(["a"]);
    expect(missingOnAndroid(APP_FEATURES, ANDROID_PUBLIC), "build these for Android too").toEqual([]);
  });
});
