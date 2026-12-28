import { describe, expect, it } from "vitest";
import { arrive, pageBefore, pageLabel, visit, wayBack, type TrailPage } from "./back-trail";

const walk = (...urls: string[]) =>
  urls.reduce<TrailPage[]>((trail, url) => {
    // Each page is named as it's left.
    const named = trail.map((p) => ({ ...p, label: p.label ?? `at ${p.path}` }));
    return visit(named, { path: url.split("?")[0], url });
  }, []);
const back = (urls: string[], fixed = { href: "/fixed", label: "Fixed" }) => {
  const trail = walk(...urls);
  return wayBack(pageBefore(trail, trail.at(-1)!.path), fixed);
};

describe("the way back", () => {
  it("leads to the page you came from", () => {
    const home = { href: "/home", label: "Home" };
    expect(back(["/home", "/stats"], home)).toEqual(home);
    expect(back(["/home", "/people/ada", "/stats"], home)).toEqual({ href: "/people/ada", label: "at /people/ada" });
    expect(back(["/search?q=stats", "/stats"], home)).toEqual({ href: "/search?q=stats", label: "Search" });
  });

  it("brings the Library back as you left it", () => {
    const urls = ["/shelf", "/shelf?status=finished&view=spines", "/profile/customize/bookcase"];
    expect(back(urls, { href: "/shelf", label: "Library" })).toEqual({ href: "/shelf?status=finished&view=spines", label: "Library" });
  });

  it("leads from the theme page to Settings, and Settings never back to it", () => {
    const settings = { href: "/settings#appearance", label: "Settings" };
    expect(back(["/home", "/settings", "/profile/customize/theme"], settings)).toEqual(settings);
    expect(walk("/home", "/settings", "/profile/customize/theme", "/settings").map((p) => p.path)).toEqual(["/home", "/settings"]);
  });

  it("knows a page you left before its scripts ran", () => {
    const settings = { href: "/settings#appearance", label: "Settings" };
    const after = (trail: TrailPage[], path: string, fixed: { href: string; label: string }) => wayBack(pageBefore(trail, path), fixed);
    const theme = arrive(walk("/home"), "/settings", "/profile/customize/theme");
    expect(theme.map((p) => p.path)).toEqual(["/home", "/settings", "/profile/customize/theme"]);
    expect(after(theme, "/profile/customize/theme", settings)).toEqual(settings);
    // It has no name to show, so a page written for another place keeps its own link.
    expect(after(arrive(walk("/home"), "/people/ada", "/stats"), "/stats", { href: "/home", label: "Home" })).toEqual({ href: "/home", label: "Home" });
    // A tab's own page starts over, with the shelf you left.
    expect(after(arrive(walk("/home", "/clubs/1"), "/shelf?view=spines", "/books/1"), "/books/1", { href: "/shelf", label: "Library" })).toEqual({ href: "/shelf?view=spines", label: "Library" });
  });

  it("adds nothing for a page it had noted, a reload, or an address typed in", () => {
    const trail = walk("/home", "/settings");
    expect(arrive(trail, "/settings", "/profile/customize/theme").map((p) => p.path)).toEqual(["/home", "/settings", "/profile/customize/theme"]);
    expect(arrive(trail, null, "/settings")).toEqual(trail);
    expect(arrive(trail, null, "/stats").map((p) => p.path)).toEqual(["/home", "/settings", "/stats"]);
  });

  it("keeps a page's own link when you arrived straight on it", () => {
    expect(back(["/stats"], { href: "/home", label: "Home" })).toEqual({ href: "/home", label: "Home" });
    expect(wayBack({ path: "/x", url: "/x", label: null }, { href: "/home", label: "Home" })).toEqual({ href: "/home", label: "Home" });
  });

  it("keeps the spot on the page it was written for", () => {
    expect(back(["/home", "/books/1", "/books/1/share"], { href: "/books/1#friends", label: "Dune" })).toEqual({ href: "/books/1#friends", label: "Dune" });
  });

  it("takes a step off when you go back, so two pages never point at each other", () => {
    const trail = walk("/home", "/clubs/1", "/clubs/1/meetings/2", "/clubs/1");
    expect(trail.map((p) => p.path)).toEqual(["/home", "/clubs/1"]);
  });

  it("never leads back to a form you're done with", () => {
    expect(walk("/clubs", "/clubs/1", "/clubs/1/meetings/new", "/clubs/1/meetings/2").map((p) => p.path)).toEqual(["/clubs", "/clubs/1", "/clubs/1/meetings/2"]);
    expect(walk("/clubs", "/clubs/1", "/clubs/1/meetings/2", "/clubs/1/meetings/2/edit", "/clubs/1").map((p) => p.path)).toEqual(["/clubs", "/clubs/1"]);
    // A person called "new" is a person.
    expect(walk("/friends", "/people/new", "/books/1").map((p) => p.path)).toEqual(["/friends", "/people/new", "/books/1"]);
  });

  it("never leads back to something you deleted", () => {
    expect(walk("/clubs", "/clubs/1", "/clubs/1/meetings/2", "/clubs/1/meetings/2/edit", "/clubs/1/meetings").map((p) => p.path)).toEqual(["/clubs", "/clubs/1", "/clubs/1/meetings"]);
  });

  it("starts over on a tab's own page, which has no way back", () => {
    const trail = walk("/home", "/books/1", "/shelf");
    expect(trail.map((p) => p.path)).toEqual(["/shelf"]);
    expect(pageBefore(trail, "/shelf")).toBeNull();
    expect(pageBefore(walk("/home"), "/shelf")).toBeNull();
  });

  it("answers for a page that's still opening", () => {
    expect(pageBefore(walk("/home"), "/stats")?.path).toBe("/home");
  });

  it("calls pages by name", () => {
    expect(pageLabel("/shelf", "Library · Book Worms", null)).toBe("Library");
    expect(pageLabel("/books/1", "Book · Book Worms", " Wind and\n Truth ")).toBe("Wind and Truth");
    expect(pageLabel("/people/ada", "Profile · Book Worms", "Ada", "Ada")).toBe("Your profile");
    expect(pageLabel("/settings", "Settings · Book Worms", "Make it yours")).toBe("Settings");
    expect(pageLabel("/authors/x", "Ursula K. Le Guin · Book Worms", "Ursula")).toBe("Ursula K. Le Guin");
    expect(pageLabel("/x", "", null)).toBeNull();
  });
});
