import { APP_FEATURES, type AppFeature } from "./app-features";
import { releasesFor, type WhatsNewItem, type WhatsNewRelease } from "./whats-new";

/**
 * What's new for the Android app: the iPhone's entries whose features Android has (`android: true`
 * in app-features.ts), so nothing is announced there before it's built. An entry that names no
 * feature is from before Android, and isn't news to it.
 */
export function releasesForAndroid(releases: WhatsNewRelease[], features: readonly AppFeature[] = APP_FEATURES): WhatsNewRelease[] {
  const there = new Set(features.filter((f) => f.android).map((f) => f.id));
  const has = (item: WhatsNewItem) => {
    const named = [item.feature ?? []].flat();
    return named.length > 0 && named.every((id) => there.has(id));
  };
  return releasesFor("ios", releases)
    .map((release) => ({ ...release, items: release.items.filter(has) }))
    .filter((release) => release.items.length > 0);
}
