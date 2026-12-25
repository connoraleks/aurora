import { describe, expect, it } from "vitest";
import { MAIN_TABS, MAIN_TAB_LABELS, SOCIAL_SECTIONS, activeTab, socialHasUnread, socialUnread, tabHref, tabTap } from "./nav";

describe("main tabs", () => {
  it("are Home, Library, Social and You, in that order", () => {
    expect(MAIN_TABS.map((t) => MAIN_TAB_LABELS[t])).toEqual(["Home", "Library", "Social", "You"]);
  });

  it("Social opens on Friends and You opens your own profile", () => {
    expect(tabHref("social", "sam")).toBe("/friends");
    expect(tabHref("you", "sam")).toBe("/people/sam");
    expect(tabHref("you")).toBe("/settings");
  });
});

describe("activeTab", () => {
  it("keeps stats under Home and book pages under Library", () => {
    expect(activeTab("/home")).toBe("home");
    expect(activeTab("/stats")).toBe("home");
    expect(activeTab("/shelf/discover")).toBe("library");
    expect(activeTab("/books/123")).toBe("library");
  });

  it("puts clubs, friends and other people's profiles under Social", () => {
    expect(activeTab("/clubs", "sam")).toBe("social");
    expect(activeTab("/clubs/abc/books/def", "sam")).toBe("social");
    expect(activeTab("/friends", "sam")).toBe("social");
    expect(activeTab("/friends/league", "sam")).toBe("social");
    expect(activeTab("/messages", "sam")).toBe("social");
    expect(activeTab("/messages/abc", "sam")).toBe("social");
    expect(activeTab("/people/priya", "sam")).toBe("social");
  });

  it("puts your own profile and your account pages under You", () => {
    expect(activeTab("/people/sam", "sam")).toBe("you");
    expect(activeTab("/people/Sam", "sam")).toBe("you");
    expect(activeTab("/settings", "sam")).toBe("you");
    expect(activeTab("/profile/customize", "sam")).toBe("you");
    expect(activeTab("/make-it-yours", "sam")).toBe("you");
    expect(activeTab("/whats-new", "sam")).toBe("you");
    expect(activeTab("/goals", "sam")).toBe("you");
  });

  it("doesn't mistake a longer username for yours", () => {
    expect(activeTab("/people/sammy", "sam")).toBe("social");
    expect(activeTab("/people/sam")).toBe("social");
  });

  it("lights nothing for pages outside the four", () => {
    expect(activeTab("/notifications", "sam")).toBeNull();
    expect(activeTab("/reports", "sam")).toBeNull();
  });
});

describe("social badges", () => {
  it("lists Friends, Clubs, then Messages", () => {
    expect(SOCIAL_SECTIONS).toEqual(["friends", "clubs", "messages"]);
  });

  it("counts each part and shows the dot when any has something new", () => {
    expect(socialUnread({ friends: 2, clubs: { a: 1, b: 3 }, messages: 5 })).toEqual({ clubs: 4, friends: 2, messages: 5 });
    expect(socialHasUnread({ friends: 0, clubs: { a: 0 }, messages: 0 })).toBe(false);
    expect(socialHasUnread({ friends: 1, clubs: {}, messages: 0 })).toBe(true);
    expect(socialHasUnread({ friends: 0, clubs: { a: 2 }, messages: 0 })).toBe(true);
    expect(socialHasUnread({ friends: 0, clubs: {}, messages: 1 })).toBe(true);
  });
});

describe("tabTap", () => {
  it("goes to the top of the page you're on", () => {
    expect(tabTap("home", "/home", true, "sam")).toBe("top");
    expect(tabTap("library", "/shelf", true, "sam")).toBe("top");
    expect(tabTap("you", "/people/Sam", true, "sam")).toBe("top");
    expect(tabTap("you", "/settings", true)).toBe("top");
  });

  it("goes back to the tab's first page from a page inside it", () => {
    expect(tabTap("library", "/books/123", true, "sam")).toBe("link");
    expect(tabTap("home", "/stats", true, "sam")).toBe("link");
    expect(tabTap("social", "/clubs/abc", true, "sam")).toBe("link");
    expect(tabTap("social", "/people/priya", true, "sam")).toBe("link");
  });

  it("opens another tab as usual", () => {
    expect(tabTap("library", "/home", true, "sam")).toBe("link");
  });

  it("loads the page afresh when it's at the top already", () => {
    expect(tabTap("library", "/shelf", false, "sam")).toBe("link");
  });

  it("stays on the part of Social that's open", () => {
    for (const scrolled of [true, false]) {
      expect(tabTap("social", "/clubs", scrolled, "sam")).toBe("top");
      expect(tabTap("social", "/friends", scrolled, "sam")).toBe("top");
      expect(tabTap("social", "/messages", scrolled, "sam")).toBe("top");
    }
  });
});
