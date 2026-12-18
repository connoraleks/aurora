import { describe, expect, it } from "vitest";
import { chipCaption, friendStatuses, matchFriends, orderFriends, readingTime, shortAgo, statusLine, statusOf } from "./friend-status";

const now = new Date("2026-12-16T20:00:00Z");
const ago = (minutes: number) => new Date(now.getTime() - minutes * 60000).toISOString();
const book = (title: string) => ({ title });

describe("friend status", () => {
  it("says how long ago in a few characters", () => {
    expect(shortAgo(ago(0), now)).toBe("now");
    expect(shortAgo(ago(12), now)).toBe("12m");
    expect(shortAgo(ago(125), now)).toBe("2h");
    expect(shortAgo(ago(60 * 24 * 3), now)).toBe("3d");
    expect(shortAgo(ago(60 * 24 * 36), now)).toBe("5w");
    expect(shortAgo(ago(60 * 24 * 400), now)).toBe("1y");
    // A clock a little ahead never shows a negative time.
    expect(shortAgo(ago(-5), now)).toBe("now");
  });

  it("says how long a book has been open", () => {
    expect(readingTime(ago(0), now)).toBe("just started");
    expect(readingTime(ago(18), now)).toBe("18 min");
    expect(readingTime(ago(65), now)).toBe("1 h 5 min");
  });

  it("keeps the newest reading session and the newest progress per friend", () => {
    const statuses = friendStatuses(
      [{ userId: "a", book: book("Open"), startedAt: ago(18) }],
      [
        { userId: "a", book: book("Older"), percent: 10, at: ago(300) },
        { userId: "b", book: book("Old"), percent: 20, at: ago(500) },
        { userId: "b", book: book("New"), percent: 62.9, at: ago(120) },
      ],
    );
    expect(statusOf(statuses, "a").reading?.book.title).toBe("Open");
    expect(statusOf(statuses, "a").latest?.book.title).toBe("Older");
    expect(statusOf(statuses, "b").latest?.book.title).toBe("New");
    expect(statusOf(statuses, "nobody")).toEqual({ reading: null, latest: null, activeAt: null });
  });

  it("writes the line under a friend's name", () => {
    const statuses = friendStatuses(
      [{ userId: "a", book: book("The Lantern Keeper"), startedAt: ago(18) }],
      [
        { userId: "a", book: book("Older"), percent: 10, at: ago(300) },
        { userId: "b", book: book("The Salt Road"), percent: 62.9, at: ago(120) },
        { userId: "c", book: book("The Glass Orchard"), percent: 100, at: ago(60 * 26) },
      ],
    );
    // Reading now wins over older progress.
    expect(statusLine(statusOf(statuses, "a"), now)).toBe("The Lantern Keeper · 18 min");
    // Percents round down, as everywhere.
    expect(statusLine(statusOf(statuses, "b"), now)).toBe("62% through The Salt Road · 2h");
    expect(statusLine(statusOf(statuses, "c"), now)).toBe("Finished The Glass Orchard · 1d");
    expect(statusLine(statusOf(statuses, "d"), now)).toBeNull();
  });

  it("writes the caption under a photo in the Friends bar", () => {
    const statuses = friendStatuses(
      [{ userId: "a", book: book("Open"), startedAt: ago(18) }],
      [
        { userId: "b", book: book("B"), percent: 5, at: ago(120) },
        { userId: "c", book: book("C"), percent: 5, at: ago(0) },
      ],
    );
    expect(chipCaption(statusOf(statuses, "a"), now)).toBe("18 min");
    expect(chipCaption(statusOf(statuses, "b"), now)).toBe("2h ago");
    expect(chipCaption(statusOf(statuses, "c"), now)).toBe("just now");
    expect(chipCaption(statusOf(statuses, "d"), now)).toBeNull();
  });

  it("says when a friend logged, for reading now that came from a log", () => {
    const statuses = friendStatuses(
      [
        { userId: "a", book: book("Carl"), startedAt: ago(4), loggedAt: ago(4) },
        { userId: "b", book: book("Piranesi"), startedAt: ago(0), loggedAt: ago(0) },
      ],
      [],
    );
    expect(statusLine(statusOf(statuses, "a"), now)).toBe("Carl · 4m ago");
    expect(chipCaption(statusOf(statuses, "a"), now)).toBe("4m ago");
    expect(chipCaption(statusOf(statuses, "b"), now)).toBe("just now");
  });

  it("counts time in the app, not only progress, for when a friend was last around", () => {
    const statuses = friendStatuses(
      [],
      [
        { userId: "sean", book: book("Carl"), percent: 40, at: ago(60 * 22) },
        { userId: "amy", book: book("A"), percent: 10, at: ago(30) },
      ],
      [
        { userId: "sean", at: ago(25) },
        { userId: "amy", at: ago(60 * 5) },
        { userId: "new", at: ago(0) },
      ],
    );
    // Sean cheered 25 minutes ago; his last log was 22 hours ago.
    expect(chipCaption(statusOf(statuses, "sean"), now)).toBe("25m ago");
    // The line still says when the progress was.
    expect(statusLine(statusOf(statuses, "sean"), now)).toBe("40% through Carl · 22h");
    // A newer log wins over an older visit.
    expect(chipCaption(statusOf(statuses, "amy"), now)).toBe("30m ago");
    // No progress to show yet.
    expect(statusLine(statusOf(statuses, "new"), now)).toBe("Active just now");
    expect(chipCaption(statusOf(statuses, "new"), now)).toBe("just now");
    const friends = ["Amy", "New", "Sean", "Zoe"].map((n) => ({ id: n.toLowerCase(), display_name: n }));
    expect(orderFriends(friends, statuses).map((f) => f.display_name)).toEqual(["New", "Sean", "Amy", "Zoe"]);
  });

  it("orders friends: reading now, then newest progress, then by name", () => {
    const friends = ["Zed", "Amy", "Bea", "Cal", "Dot"].map((n) => ({ id: n.toLowerCase(), display_name: n }));
    const statuses = friendStatuses(
      [
        { userId: "zed", book: book("Z"), startedAt: ago(40) },
        { userId: "cal", book: book("C"), startedAt: ago(5) },
      ],
      [
        { userId: "amy", book: book("A"), percent: 10, at: ago(600) },
        { userId: "dot", book: book("D"), percent: 10, at: ago(60) },
        { userId: "zed", book: book("Z"), percent: 10, at: ago(1) },
      ],
    );
    expect(orderFriends(friends, statuses).map((f) => f.display_name)).toEqual(["Cal", "Zed", "Dot", "Amy", "Bea"]);
    // The list it was given stays as it was.
    expect(friends[0].display_name).toBe("Zed");
  });

  it("finds friends by name or @username", () => {
    const friends = [
      { username: "maya_reads", display_name: "Maya Okafor" },
      { username: "theo", display_name: "Theo Lind" },
    ];
    expect(matchFriends(friends, "may")).toEqual([friends[0]]);
    expect(matchFriends(friends, "@THEO")).toEqual([friends[1]]);
    expect(matchFriends(friends, "lind")).toEqual([friends[1]]);
    expect(matchFriends(friends, "maya reads")).toEqual([friends[0]]);
    expect(matchFriends(friends, "m")).toEqual([]);
    expect(matchFriends(friends, "zz")).toEqual([]);
  });
});
