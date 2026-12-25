import { describe, expect, it } from "vitest";
import {
  chatRows,
  type ChatMessage,
  type Conversation,
  conversationName,
  conversationPreview,
  coverHint,
  coverLine,
  dayLabel,
  eventHref,
  eventLine,
  linkParts,
  mergeLatest,
  mergeOlder,
  sendProblem,
  writingNote,
} from "./chat";

const ana = { id: "ana", username: "ana", display_name: "Ana", avatar_url: null };
const ben = { id: "ben", username: "ben", display_name: "Ben", avatar_url: null };
const piranesi = { id: "b1", title: "Piranesi", authors: ["Susanna Clarke"], cover_url: null };

function message(id: string, at: string, over: Partial<ChatMessage> = {}): ChatMessage {
  return {
    id, kind: "text", state: "open", created_at: at, edited_at: null, author: ana, body: `words ${id}`, client_id: null, event: null, hidden: false,
    book: null, percent: null, covered_by_other: false, can_reveal: false, reply: null, reactions: [], ...over,
  };
}
const friends = (over: Partial<Conversation> = {}): Conversation => ({
  id: "c1", kind: "friends", at: "2026-12-24T12:00:00+00:00", muted: false, unread: 0, writing: "yes", last: null, club: null, friend: ana, ...over,
});
const club = (over: Partial<Conversation> = {}): Conversation =>
  friends({ kind: "club", friend: null, club: { id: "k1", name: "Night Owls", role: "member", members: 4, book: null }, ...over });

describe("covered messages", () => {
  it("say which book and when they open, never the words", () => {
    expect(coverLine("Piranesi", 41.2)).toBe("About Piranesi. Opens when you reach 42%.");
    expect(coverLine("Piranesi", 100)).toBe("About Piranesi. Opens when you finish it.");
    expect(coverLine("Piranesi", 0)).toBe("About Piranesi. Opens when you start it.");
  });

  it("tell the writer who they are covered for", () => {
    expect(coverHint(41.2)).toBe("Covered for anyone who hasn't reached 42%");
    expect(coverHint(100)).toBe("Covered for anyone who hasn't finished");
    expect(coverHint(0)).toBe("Covered for anyone who doesn't have it");
  });
});

describe("the Messages list", () => {
  it("is named after the club or the friend", () => {
    expect(conversationName(club())).toBe("Night Owls");
    expect(conversationName(friends())).toBe("Ana");
    expect(conversationName(friends({ friend: null }))).toBe("Former member");
  });

  it("previews the last message", () => {
    const at = "2026-12-24T12:00:00+00:00";
    expect(conversationPreview(friends({ last: message("1", at) }), "ben", true)).toBe("words 1");
    expect(conversationPreview(friends({ last: message("1", at, { author: ben }) }), "ben", true)).toBe("You: words 1");
    expect(conversationPreview(club({ last: message("1", at) }), "ben", true)).toBe("Ana: words 1");
    expect(conversationPreview(friends({ last: message("1", at, { body: "oh shit" }) }), "ben", true)).toBe("oh s•••");
    expect(conversationPreview(friends({ last: message("1", at, { body: "oh shit" }) }), "ben", false)).toBe("oh shit");
    expect(conversationPreview(friends({ last: message("1", at, { body: "a\n\nb" }) }), "ben", true)).toBe("a b");
  });

  it("previews what can't be read without giving it away", () => {
    const at = "2026-12-24T12:00:00+00:00";
    expect(conversationPreview(friends({ last: message("1", at, { state: "covered", body: null, book: piranesi, percent: 40 }) }), "ben", true)).toBe("Wrote about Piranesi");
    expect(conversationPreview(club({ last: message("1", at, { state: "covered", body: null, book: piranesi, percent: 40 }) }), "ben", true)).toBe("Ana wrote about Piranesi");
    expect(conversationPreview(club({ last: message("1", at, { state: "deleted", body: null }) }), "ben", true)).toBe("Message deleted");
    expect(conversationPreview(club({ last: message("1", at, { state: "hidden", body: null }) }), "ben", true)).toBe("Hidden by a club admin");
    expect(conversationPreview(club({ last: message("1", at, { kind: "event", body: null, event: { type: "joined" } }) }), "ben", true)).toBe("Ana joined");
    expect(conversationPreview(club(), "ben", true)).toBe("No messages yet");
  });
});

describe("club news in the chat", () => {
  const zone = "America/New_York";
  it("reads as one line", () => {
    expect(eventLine({ type: "meeting", meeting_id: "m", title: "Part two", starts_at: "2026-12-30T00:00:00Z" }, "Ana", zone)).toBe("Ana scheduled Part two, Tue, Dec 29, 7:00 PM");
    expect(eventLine({ type: "meeting", title: "Part two", canceled: true }, "Ana", zone)).toBe("Ana scheduled Part two, now canceled");
    expect(eventLine({ type: "nominating", title: "January pick" }, "Ana", zone)).toBe("Nominations are open for January pick");
    expect(eventLine({ type: "voting", title: "January pick" }, "Ana", zone)).toBe("Voting is open for January pick");
    expect(eventLine({ type: "poll", title: "Snacks?" }, "Ana", zone)).toBe("Ana started a poll: Snacks?");
    expect(eventLine({ type: "book", title: "Piranesi", status: "current" }, "Ana", zone)).toBe("The club is now reading Piranesi");
    expect(eventLine({ type: "book", title: "Piranesi", status: "upcoming" }, "Ana", zone)).toBe("Ana added Piranesi to the reading list");
    expect(eventLine({ type: "book", title: "Piranesi", status: "finished" }, "Ana", zone)).toBe("Ana added Piranesi to past books");
    expect(eventLine({ type: "joined" }, "Ana", zone)).toBe("Ana joined");
    expect(eventLine({ type: "something newer" }, "Ana", zone)).toBe("News from the club");
  });

  it("leads to what it's about", () => {
    expect(eventHref({ type: "meeting", meeting_id: "m" }, "k1", ana)).toBe("/clubs/k1/meetings/m");
    expect(eventHref({ type: "voting" }, "k1", ana)).toBe("/clubs/k1/vote");
    expect(eventHref({ type: "poll" }, "k1", ana)).toBe("/clubs/k1/polls");
    expect(eventHref({ type: "book", book_id: "b1" }, "k1", ana)).toBe("/books/b1");
    expect(eventHref({ type: "joined" }, "k1", ana)).toBe("/people/ana");
    expect(eventHref({ type: "joined" }, "k1", null)).toBeNull();
  });
});

describe("linkParts", () => {
  it("picks out web addresses, without the punctuation after them", () => {
    expect(linkParts("Zoom: https://zoom.us/j/1?a=b. See you!")).toEqual([
      { text: "Zoom: " },
      { text: "https://zoom.us/j/1?a=b", href: "https://zoom.us/j/1?a=b" },
      { text: ". See you!" },
    ]);
    expect(linkParts("no links")).toEqual([{ text: "no links" }]);
  });

  it("never makes a link of anything but http and https", () => {
    expect(linkParts("javascript:alert(1) file:///etc")).toEqual([{ text: "javascript:alert(1) file:///etc" }]);
  });
});

describe("dayLabel", () => {
  const now = new Date("2026-12-24T20:00:00Z").getTime();
  it("names the day in the reader's own zone", () => {
    expect(dayLabel("2026-12-24T03:00:00Z", "UTC", now)).toBe("Today");
    // Still the 23rd in New York.
    expect(dayLabel("2026-12-24T03:00:00Z", "America/New_York", now)).toBe("Yesterday");
    expect(dayLabel("2026-12-20T12:00:00Z", "UTC", now)).toBe("Sunday");
    expect(dayLabel("2026-12-17T12:00:00Z", "UTC", now)).toBe("Thu, Dec 17");
    expect(dayLabel("2025-12-17T12:00:00Z", "UTC", now)).toBe("Dec 17, 2025");
  });
});

describe("chatRows", () => {
  const now = new Date("2026-12-24T20:00:00Z").getTime();
  it("puts a heading on each day and joins what one person says in a row", () => {
    const rows = chatRows(
      [
        message("1", "2026-12-23T10:00:00+00:00"),
        message("2", "2026-12-24T10:00:00+00:00"),
        message("3", "2026-12-24T10:01:00+00:00"),
        message("4", "2026-12-24T10:02:00+00:00", { author: ben }),
        message("5", "2026-12-24T11:30:00+00:00", { author: ben }),
      ],
      { timeZone: "UTC", now },
    );
    expect(rows.map((r) => (r.type === "day" ? r.label : `${r.message.id}${r.first ? "+" : ""}${r.last ? "-" : ""}`))).toEqual([
      "Yesterday", "1+-", "Today", "2+", "3-", "4+-", "5+-",
    ]);
  });

  it("lets a line of club news break a run", () => {
    const rows = chatRows(
      [
        message("1", "2026-12-24T10:00:00+00:00"),
        message("2", "2026-12-24T10:00:30+00:00", { kind: "event", body: null, event: { type: "joined" } }),
        message("3", "2026-12-24T10:01:00+00:00"),
      ],
      { timeZone: "UTC", now },
    );
    expect(rows.filter((r) => r.type === "message").map((r) => r.type === "message" && [r.first, r.last])).toEqual([[true, true], [true, true], [true, true]]);
  });
});

describe("keeping an open chat current", () => {
  const t = (n: number) => `2026-12-24T10:00:0${n}+00:00`;
  const page = (messages: ChatMessage[], next: { before: string; before_id: string } | null = null) => ({ messages: [...messages].reverse(), next });

  it("takes the newest page as the truth and keeps what was loaded before it", () => {
    const have = { messages: [message("1", t(1)), message("2", t(2)), message("3", t(3))], next: null };
    // 2 was edited, 3 is gone (its writer was blocked) and 4 is new.
    const got = mergeLatest(have, page([message("2", t(2), { body: "edited" }), message("4", t(4))], { before: t(2), before_id: "2" }));
    expect(got.messages.map((m) => m.body)).toEqual(["words 1", "edited", "words 4"]);
    expect(got.next).toBeNull();
  });

  it("starts over when more came in than a page holds, so nothing is skipped", () => {
    const have = { messages: [message("1", t(1))], next: null };
    const next = { before: t(5), before_id: "5" };
    const got = mergeLatest(have, page([message("5", t(5)), message("6", t(6))], next));
    expect(got.messages.map((m) => m.id)).toEqual(["5", "6"]);
    expect(got.next).toEqual(next);
  });

  it("empties a chat whose last message is gone", () => {
    expect(mergeLatest({ messages: [message("1", t(1))], next: null }, page([])).messages).toEqual([]);
  });

  it("puts an older page in front, once", () => {
    const have = { messages: [message("3", t(3))], next: { before: t(3), before_id: "3" } };
    const older = page([message("1", t(1)), message("2", t(2)), message("3", t(3))]);
    expect(mergeOlder(have, older).messages.map((m) => m.id)).toEqual(["1", "2", "3"]);
    expect(mergeOlder(have, older).next).toBeNull();
  });
});

describe("why you can't write", () => {
  it("says what is in the way", () => {
    expect(writingNote("yes", "Ana")).toBeNull();
    expect(writingNote("not_friends", "Ana")).toBe("You and Ana aren't friends on Book Worms, so you can't message each other.");
    expect(writingNote("off_me", "Ana")).toBe("You turned messages off in Settings.");
    expect(writingNote("off_them", "Ana")).toBe("Ana isn't taking messages right now.");
    expect(writingNote("no", "Ana")).toBe("You can't write here anymore.");
  });

  it("explains a message that wasn't sent", () => {
    expect(sendProblem("54000")).toBe("That's a lot of messages at once. Wait a moment, then try again.");
    expect(sendProblem("42501")).toBe("You can't write here right now.");
    expect(sendProblem("P0002")).toBe("The message you replied to is gone.");
    expect(sendProblem(undefined)).toBe("Not sent. Check your connection and try again.");
  });
});
