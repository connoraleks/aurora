import { APP_STORE_ID } from "./app-store-updates.mjs";

/**
 * "There's a newer version": what the apps and the website ask /api/v1/app-version, and
 * the rules for when each shows its notice. No network here, so app-update.test.ts checks it.
 *
 * iPhone: the newest App Store version and the newest TestFlight build that outside testers
 * can install. Both come from what the club's Discord updates already announced
 * (app.config 'store_updates_state', see src/lib/store-updates.ts), so the notice appears the
 * moment the post goes out and never for a build testers can't get yet.
 * Android: `NEWEST_ANDROID_VERSION`, raised by hand once Google Play has a version for everyone.
 * Website: the commit the live site was built from. A tab still running an older build offers
 * to reload.
 */
export interface AppVersionInfo {
  ios: {
    /** Newest version on the App Store, e.g. "1.2.0". */
    version: string | null;
    /**
     * The oldest version that still works. An older app asks its reader to update each time it
     * opens. Only 1.4 and later know how: the ones before never look at this.
     */
    oldest: string;
    /** Newest TestFlight build outside testers can install, e.g. 16. */
    testflightBuild: number | null;
    appStoreUrl: string;
    testflightUrl: string;
  };
  android: {
    /** Newest version on Google Play, or null while there is none. */
    version: string | null;
    /** The oldest version that still works, as on the iPhone. */
    oldest: string;
    url: string;
  };
  /** The commit the live website was built from (null when not deployed, e.g. local dev). */
  web: string | null;
  /** Parts of the iPhone app that can be switched off without a new version. */
  features: AppFeatures;
}

export interface AppFeatures {
  /**
   * Listening in the iPhone reader: following an audiobook by the sound the phone is playing.
   * False hides it and offers Follow along instead, on each phone the next time it is online.
   */
  listening: boolean;
}

/** To switch one off, set it to false here and merge; phones hear about it within minutes of the deploy. */
export const APP_FEATURES: AppFeatures = { listening: true };

export const IOS_APP_STORE_URL = `https://apps.apple.com/app/id${APP_STORE_ID}`;
/** Opens Book Worms in Apple's TestFlight app. */
export const IOS_TESTFLIGHT_URL = `itms-beta://beta.itunes.apple.com/v1/app/${APP_STORE_ID}`;

/**
 * Raise this only when an old version can't be kept working with the database any longer, once a
 * newer one is on the App Store. supabase/tests/shipped-apps.test.ts checks every release from here on.
 */
export const OLDEST_IOS_VERSION = "1.0.0";

export const ANDROID_URL = "https://play.google.com/store/apps/details?id=live.bookworms.app";

/** The version (`versionName`) everyone can get on Google Play. Null says nothing to anybody. */
export const NEWEST_ANDROID_VERSION: string | null = null;

/** Raise this as OLDEST_IOS_VERSION, and never above the newest one. */
export const OLDEST_ANDROID_VERSION = "0.1";

/** Builds the public answer from the Discord updates' remembered state. */
export function versionInfoFrom(state: unknown, webBuild: string | null | undefined): AppVersionInfo {
  const s = state && typeof state === "object" ? (state as Record<string, unknown>) : {};
  const version = typeof s.release === "string" && /^\d+(\.\d+){0,3}$/.test(s.release) ? s.release : null;
  const build = Number.isInteger(s.testflight) && (s.testflight as number) > 0 ? (s.testflight as number) : null;
  return {
    ios: { version, oldest: OLDEST_IOS_VERSION, testflightBuild: build, appStoreUrl: IOS_APP_STORE_URL, testflightUrl: IOS_TESTFLIGHT_URL },
    android: { version: NEWEST_ANDROID_VERSION, oldest: OLDEST_ANDROID_VERSION, url: ANDROID_URL },
    web: webBuild?.trim() || null,
    features: APP_FEATURES,
  };
}

/** The website: offer a reload when the live site was built from a different commit than this tab. */
export function webUpdateReady(mine: string | null | undefined, live: string | null | undefined): boolean {
  return Boolean(mine && live && mine !== live);
}
