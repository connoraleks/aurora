/**
 * "What's new": the big features of each update, with a one-line how-to and a button that
 * goes straight to the feature. One list for the website and the iPhone app: the app reads it
 * from GET /api/v1/whats-new, so changing the words here never needs an App Store update.
 *
 * Adding an update: a new file in `whats-new/`, named for the day and what it is about
 * (`2026-12-30-finish-times.ts`). One file each, so two pull requests never change the same lines.
 * Keep it to 3-6 highlights that people will notice (fixes belong in the TestFlight notes).
 * `liveAt` is about when its pull request merges: the website shows it from the next deploy, and the
 * iPhone app only once the person runs a build made after that time (so nobody is told about something
 * their app doesn't have yet). scripts/merge-order.mjs says when it has to be set again.
 * `ios/scripts/release-testflight.sh --whats-new` drafts one from the merged pull requests.
 *
 * Mark the one or two biggest things of a busy stretch `headline: true`: somebody who skipped many
 * updates (one App Store version to the next) gets those first, not whatever merged last.
 */

/** Where an entry's button goes. Each platform maps these to its own screens. */
export const WHATS_NEW_TARGETS = [
  "home",
  "library",
  "discover",
  "import",
  "find-book",
  "search",
  "clubs",
  "friends",
  "messages",
  "league",
  "stats",
  "goals",
  "settings",
  "make-it-yours",
] as const;
export type WhatsNewTarget = (typeof WHATS_NEW_TARGETS)[number];

/** Icons both platforms can draw (SF Symbols on iPhone, line icons on the web). */
export const WHATS_NEW_ICONS = [
  "sparkles",
  "download",
  "check",
  "people",
  "list",
  "bolt",
  "book",
  "star",
  "chart",
  "search",
] as const;
export type WhatsNewIcon = (typeof WHATS_NEW_ICONS)[number];

export type WhatsNewPlatform = "web" | "ios";

export type WhatsNewItem = {
  title: string;
  /** One short sentence on how to use it. */
  how: string;
  icon: WhatsNewIcon;
  action?: { label: string; to: WhatsNewTarget };
  /** Leave out when it's on both (the usual case: web and iPhone stay at parity). */
  platforms?: WhatsNewPlatform[];
  /** Listed first when the pop-up has more highlights than it shows at once (`popupOrder`). */
  headline?: boolean;
  /** Which feature it is about: its id in app-features.ts, or several. Every entry on iPhone needs it. */
  feature?: string | readonly string[];
};

export type WhatsNewRelease = {
  /** Unique, and later ones sort after earlier ones: a phone or browser remembers the last it showed. */
  id: string;
  /** ISO time the last of its features merged to main. */
  liveAt: string;
  items: WhatsNewItem[];
};

/** What a file in `whats-new/` holds. Its id is made from `liveAt`; the ones from before that have their own. */
export type WhatsNewEntry = Omit<WhatsNewRelease, "id"> & { id?: string };

/**
 * The files of `whats-new/` as one list, newest first. `files` is keyed by path. A lowercase time
 * sorts after the letters old ids end in: "2026-12-29t18:00:00z-..." is newer than "2026-12-29g".
 */
export function releasesFromFiles(files: Record<string, WhatsNewEntry>): WhatsNewRelease[] {
  return newestFirst(
    Object.entries(files).map(([path, entry]) => ({
      ...entry,
      id: entry.id ?? `${entry.liveAt.toLowerCase()}-${path.replace(/^.*\/|\.ts$/g, "")}`,
    })),
  );
}

function newestFirst(releases: WhatsNewRelease[]): WhatsNewRelease[] {
  return releases.sort((a, b) => (a.id < b.id ? 1 : a.id > b.id ? -1 : 0));
}

/** "December 12, 2026": the same on the server and in every browser. */
export function releaseLabel(release: Pick<WhatsNewRelease, "liveAt">): string {
  return new Date(release.liveAt).toLocaleDateString("en-US", {
    month: "long",
    day: "numeric",
    year: "numeric",
    timeZone: "UTC",
  });
}

/** How long after going live an update is still worth popping up (Settings always has it). */
export const WHATS_NEW_SHOW_DAYS = 45;

/** The releases this platform has, newest first, with only its items. */
export function releasesFor(platform: WhatsNewPlatform, releases: WhatsNewRelease[]): WhatsNewRelease[] {
  return newestFirst(
    releases
      .map((r) => ({ ...r, items: r.items.filter((i) => !i.platforms || i.platforms.includes(platform)) }))
      .filter((r) => r.items.length > 0),
  );
}

/** How many highlights the pop-up lists before "Show N more". */
export const WHATS_NEW_POPUP_ITEMS = 6;

/**
 * How many of `total` highlights the pop-up lists at first. One or two more than the usual
 * number are simply shown, so nobody taps "Show 1 more".
 */
export function popupFirst(total: number): number {
  return total <= WHATS_NEW_POPUP_ITEMS + 2 ? total : WHATS_NEW_POPUP_ITEMS;
}

/**
 * The order the pop-up lists its highlights in. When they all show, newest first as they come.
 * When most wait behind "Show N more", the headlines lead, so an iPhone going from 1.2.1 to 1.3
 * (48 highlights) opens on the big ones rather than the last six to merge.
 */
export function popupOrder<T extends Pick<WhatsNewItem, "headline">>(items: T[]): T[] {
  if (popupFirst(items.length) === items.length) return items;
  return [...items.filter((i) => i.headline), ...items.filter((i) => !i.headline)];
}

/**
 * The releases to pop up, newest first: every one that is live (for this app build), newer
 * than the last one this device has seen, went live after the person joined (new members get
 * Getting started instead) and isn't stale. All of them, not only the newest: an iPhone that
 * goes from one App Store version to the next skips many releases at once, and so does a
 * browser after a busy week. The first is the one to remember as seen.
 */
export function releasesToShow(
  releases: WhatsNewRelease[],
  {
    seenId,
    joinedAt,
    builtAt,
    now = new Date(),
  }: { seenId: string | null; joinedAt: string | null; builtAt?: Date | null; now?: Date },
): WhatsNewRelease[] {
  const cutoff = now.getTime() - WHATS_NEW_SHOW_DAYS * 86_400_000;
  const joined = joinedAt ? Date.parse(joinedAt) : null;
  const limit = Math.min(now.getTime(), builtAt ? builtAt.getTime() : Infinity);
  return newestFirst(
    releases.filter((release) => {
      const live = Date.parse(release.liveAt);
      if (live > limit) return false; // not in this build (or not deployed yet)
      if (seenId && release.id <= seenId) return false;
      if (live < cutoff) return false;
      return joined === null || live > joined;
    }),
  );
}
