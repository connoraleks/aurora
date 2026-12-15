/**
 * The thinking part of the club's Discord updates (src/lib/store-updates.ts): given what the
 * App Store says now and what we announced before, decide what to post and what to remember.
 * No network and no database here, so src/domain/app-store-updates.test.ts can check every case.
 *
 * What gets remembered (the "state", kept in the database: app.config 'store_updates_state'):
 *   release     the newest App Store version already announced, e.g. "1.1.0"
 *   testflight  the highest TestFlight build number already announced, e.g. 11
 *   review      the last App Review status seen for each version, e.g. { "1.1.0": "IN_REVIEW" }
 * A part that has never been seen is remembered without a post, so turning this on (or clearing
 * the state) never announces old news.
 */

export const APP_NAME = "Book Worms";
export const APP_STORE_ID = "6845326440";
export const APP_STORE_URL = `https://apps.apple.com/app/id${APP_STORE_ID}`;
export const EVENT_KINDS = ["release", "testflight", "review"];
/** The wide picture under a release post: the same share card bookworms.live links unfurl with. */
export const SHARE_CARD_URL = "https://bookworms.live/opengraph-image.jpg";
/** The app icon, for when the App Store's copy of it couldn't be read. */
export const FALLBACK_ICON_URL =
  "https://raw.githubusercontent.com/connoraleks/aurora/main/ios/Aurora/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png";

/** Discord allows 2,000 characters of text and 4,096 in an embed; notes stay well inside both. */
const NOTES_LIMIT = 1800;
/** The purple of the app's glow, as Discord wants it (a number). */
const EMBED_COLOR = 0x8b5cf6;

/** "release, testflight" → ["release", "testflight"]. Unknown words are dropped. */
export function parseEvents(value) {
  const wanted = String(value ?? "")
    .split(",")
    .map((word) => word.trim().toLowerCase())
    .filter((word) => EVENT_KINDS.includes(word));
  return wanted.length > 0 ? [...new Set(wanted)] : ["release"];
}

/** Compares "1.10.0" with "1.9": positive when `a` is newer. Missing parts count as 0. */
export function compareVersions(a, b) {
  const parts = (v) => String(v ?? "").split(".").map((n) => Number.parseInt(n, 10) || 0);
  const [x, y] = [parts(a), parts(b)];
  for (let i = 0; i < Math.max(x.length, y.length); i += 1) {
    const diff = (x[i] ?? 0) - (y[i] ?? 0);
    if (diff !== 0) return diff;
  }
  return 0;
}

export function trimNotes(notes) {
  const text = String(notes ?? "").trim();
  return text.length <= NOTES_LIMIT ? text : `${text.slice(0, NOTES_LIMIT).trimEnd()}…`;
}

/**
 * Everything we post goes through here, so nothing can ping @everyone, and every post carries
 * the app's name and icon (not Discord's blank webhook face).
 */
function message(content, embed, icon) {
  return {
    username: APP_NAME,
    avatar_url: icon || FALLBACK_ICON_URL,
    content,
    embeds: embed ? [{ color: EMBED_COLOR, ...embed }] : [],
    allowed_mentions: { parse: [] },
  };
}

/** @param {{ version: string, notes?: string, url?: string, icon?: string }} release */
export function releaseMessage({ version, notes, url, icon }) {
  const body = trimNotes(notes);
  return message(
    `**${APP_NAME} ${version} is out on the App Store.** Open the App Store on your iPhone or iPad to update.`,
    {
      title: body ? `What's new in ${version}` : `${APP_NAME} on the App Store`,
      url: url || APP_STORE_URL,
      ...(body ? { description: body } : {}),
      image: { url: SHARE_CARD_URL },
    },
    icon,
  );
}

/** @param {{ version: string, build: number, notes?: string, icon?: string }} build */
export function testflightMessage({ version, build, notes, icon }) {
  const body = trimNotes(notes);
  return message(
    `**${APP_NAME} ${version} (${build}) is ready in TestFlight.** Open TestFlight on your iPhone or iPad to update.`,
    // The icon sits beside the notes so a beta post looks different from a release at a glance.
    body ? { title: "What to test", description: body, thumbnail: { url: icon || FALLBACK_ICON_URL } } : null,
    icon,
  );
}

/** App Review statuses worth a post. Going live is the "release" post, so it isn't here. */
const REVIEW_WORDS = {
  WAITING_FOR_REVIEW: "is waiting for App Review",
  IN_REVIEW: "is in review with Apple",
  PENDING_DEVELOPER_RELEASE: "was approved by Apple and is waiting to be released",
  PENDING_APPLE_RELEASE: "was approved by Apple and is on its way to the App Store",
  REJECTED: "needs changes before Apple will approve it",
  METADATA_REJECTED: "needs changes to its listing before Apple will approve it",
};

/** @param {{ version: string, status: string, icon?: string }} review */
export function reviewMessage({ version, status, icon }) {
  const words = REVIEW_WORDS[status];
  return words ? message(`${APP_NAME} ${version} ${words}.`, null, icon) : null;
}

export function testMessage() {
  return message(
    `Test post: ${APP_NAME} updates will show up here when a new version reaches the App Store or TestFlight.`,
    null,
  );
}

/**
 * @param state    what was remembered last time ({} the first time)
 * @param snapshot what the stores say now. A part that couldn't be read is left out (undefined)
 *                 and is then neither posted nor forgotten:
 *                   release: { version, notes, url, icon }
 *                   builds:  [{ version, build, state, notes }]  (state = TestFlight external state)
 *                   reviews: [{ version, status }]
 * @param events   which kinds to post: "release", "testflight", "review"
 * @returns posts to send, in order. Each has `message` (the Discord payload), `summary` (safe to
 *          print in a public log) and `remember(state)`, which returns the state to keep once
 *          that post went out. `state` is what to keep even if nothing is posted.
 */
export function plan(state, snapshot, events) {
  let next = { ...state };
  const posts = [];
  // The App Store's own copy of the icon, so a new icon shows up here without a code change.
  const icon = snapshot.release?.icon || undefined;

  if (events.includes("release") && snapshot.release?.version) {
    const { version } = snapshot.release;
    if (!next.release) {
      next = { ...next, release: version };
    } else if (compareVersions(version, next.release) > 0) {
      posts.push({
        summary: `release ${version}`,
        message: releaseMessage(snapshot.release),
        remember: (s) => ({ ...s, release: version }),
      });
    }
  }

  if (events.includes("testflight") && snapshot.builds) {
    // Only builds that outside testers can install right now. Several new at once: just the newest.
    const ready = snapshot.builds
      .filter((b) => b.state === "IN_BETA_TESTING" && Number.isInteger(b.build))
      .sort((a, b) => b.build - a.build)[0];
    if (!Number.isInteger(next.testflight)) {
      next = { ...next, testflight: ready?.build ?? 0 };
    } else if (ready && ready.build > next.testflight) {
      posts.push({
        summary: `testflight ${ready.version} (${ready.build})`,
        message: testflightMessage({ ...ready, icon }),
        remember: (s) => ({ ...s, testflight: ready.build }),
      });
    }
  }

  if (events.includes("review") && snapshot.reviews) {
    const firstLook = !next.review;
    let seen = { ...(next.review ?? {}) };
    for (const { version, status } of snapshot.reviews) {
      if (!version || !status || seen[version] === status) continue;
      const post = firstLook ? null : reviewMessage({ version, status, icon });
      if (post) {
        posts.push({
          summary: `review ${version} ${status}`,
          message: post,
          remember: (s) => ({ ...s, review: { ...(s.review ?? {}), [version]: status } }),
        });
      } else {
        seen = { ...seen, [version]: status };
      }
    }
    next = { ...next, review: seen };
  }

  return { state: next, posts };
}
