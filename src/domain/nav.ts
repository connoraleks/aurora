/**
 * The app's four sections, the same on the website and the iPhone app (MainTabView.Tab):
 * Home, Library, Social (clubs and friends behind one switch) and You (your own profile,
 * with settings and the rest of your account in its menu). The names say what kind of place
 * each is, not what's on the shelf, so they still fit when the app holds more than books.
 */
export const MAIN_TABS = ["home", "library", "social", "you"] as const;
export type MainTab = (typeof MAIN_TABS)[number];

export const MAIN_TAB_LABELS: Record<MainTab, string> = { home: "Home", library: "Library", social: "Social", you: "You" };

/** Social's two halves, in switch order. It opens on Friends (Connor, 2026-12-15). */
export const SOCIAL_SECTIONS = ["friends", "clubs"] as const;
export type SocialSection = (typeof SOCIAL_SECTIONS)[number];

/** Where each tab goes. `me` is your username; without it You has nowhere better than Settings. */
export function tabHref(tab: MainTab, me?: string): string {
  switch (tab) {
    case "home":
      return "/home";
    case "library":
      return "/shelf";
    case "social":
      return "/friends";
    case "you":
      return me ? `/people/${me}` : "/settings";
  }
}

/**
 * The tab a page belongs to, or null for pages outside all four (notifications, the
 * operators' reports inbox). Stats is a page behind Home's "This week". Someone else's
 * profile is Social; your own, and everything in its Account menu, is You.
 */
export function activeTab(pathname: string, me?: string): MainTab | null {
  const [first, second, third] = pathname.split("?")[0].split("/").filter(Boolean);
  switch (first) {
    case "home":
    case "stats":
      return "home";
    case "shelf":
    case "books":
      return "library";
    case "clubs":
    case "friends":
      return "social";
    case "people":
      return me && second?.toLowerCase() === me.toLowerCase() ? "you" : "social";
    case "profile":
      // Bookcase look, opened from your books.
      return third === "bookcase" ? "library" : "you";
    case "settings":
    case "whats-new":
    case "goals":
      return "you";
    default:
      return null;
  }
}

/**
 * What a tap on a tab does. On the tab's own first page it goes to the top of the page, like a
 * second tap on an iPhone tab (TabReselect.swift); from any other page it's a plain link.
 * Already at the top, the link loads the page afresh, except on Social: its first page is
 * whichever half is open, and a tap shouldn't flip Clubs over to Friends.
 */
export function tabTap(tab: MainTab, pathname: string, scrolled: boolean, me?: string): "link" | "top" {
  const page = pathname.toLowerCase();
  if (tab === "social" && (page === "/clubs" || page === "/friends")) return "top";
  return scrolled && page === tabHref(tab, me).toLowerCase() ? "top" : "link";
}

/** Unread counts as the nav shows them (see `notification_badges()`). */
export interface NavBadges {
  friends: number;
  clubs: Record<string, number>;
}

/** How many unread things wait in each half of Social. */
export function socialUnread(badges: NavBadges): Record<SocialSection, number> {
  return {
    clubs: Object.values(badges.clubs).reduce((sum, n) => sum + Math.max(0, n), 0),
    friends: Math.max(0, badges.friends),
  };
}

/** The Social tab shows a dot when either half has something new. */
export function socialHasUnread(badges: NavBadges): boolean {
  const unread = socialUnread(badges);
  return unread.clubs + unread.friends > 0;
}
