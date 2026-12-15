import { describe, expect, it } from "vitest";
import { MAIN_TABS, MAIN_TAB_LABELS, SOCIAL_SECTIONS, activeTab, socialHasUnread, socialUnread, tabHref } from "./nav";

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
    expect(activeTab("/people/priya", "sam")).toBe("social");
  });

  it("puts your own profile and your account pages under You", () => {
    expect(activeTab("/people/sam", "sam")).toBe("you");
    expect(activeTab("/people/Sam", "sam")).toBe("you");
    expect(activeTab("/settings", "sam")).toBe("you");
    expect(activeTab("/profile/customize", "sam")).toBe("you");
    expect(activeTab("/whats-new", "sam")).toBe("you");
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
  it("lists Friends before Clubs", () => {
    expect(SOCIAL_SECTIONS).toEqual(["friends", "clubs"]);
  });

  it("counts each half and shows the dot when either has something new", () => {
    expect(socialUnread({ friends: 2, clubs: { a: 1, b: 3 } })).toEqual({ clubs: 4, friends: 2 });
    expect(socialHasUnread({ friends: 0, clubs: { a: 0 } })).toBe(false);
    expect(socialHasUnread({ friends: 1, clubs: {} })).toBe(true);
    expect(socialHasUnread({ friends: 0, clubs: { a: 2 } })).toBe(true);
  });
});
