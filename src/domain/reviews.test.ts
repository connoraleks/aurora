import { describe, expect, it } from "vitest";
import { parseReviewCard, parseReviewCards, replyError, replyLabel, reviewPart, reviewShieldText, reviewVerb, reviewWaitsText } from "./reviews";

const card = { status: "finished", rating: 8, review: "Loved it", finished_on: "2026-12-10", at: "2026-12-11T09:00:00Z" };

describe("a review in Activity", () => {
  it("says finished for a book finished that week, whatever came with it", () => {
    expect(reviewVerb(card)).toBe("finished");
    expect(reviewVerb({ ...card, rating: null, review: null })).toBe("finished");
  });

  it("says reviewed or rated for an older book they came back to", () => {
    expect(reviewVerb({ ...card, finished_on: "2026-06-01" })).toBe("reviewed");
    expect(reviewVerb({ ...card, finished_on: null, review: null })).toBe("rated");
    // Stars on a book they're still in.
    expect(reviewVerb({ ...card, status: "reading", finished_on: null, review: null })).toBe("rated");
  });

  it("says when they put it down", () => {
    expect(reviewVerb({ ...card, status: "did_not_finish" })).toBe("didn't finish");
  });

  it("falls back to finished for a finish with nothing else known", () => {
    expect(reviewVerb({ ...card, finished_on: null, rating: null, review: null })).toBe("finished");
  });

  it("names what a cheer or a reply is about", () => {
    expect(reviewPart({ review: "Loved it", rating: 8 })).toBe("review");
    expect(reviewPart({ review: null, rating: 8 })).toBe("rating");
    expect(reviewPart({ review: null, rating: null })).toBe("finish");
    expect(reviewPart({ review: "", rating: null })).toBe("finish");
  });
});

describe("replies", () => {
  it("labels the button", () => {
    expect(replyLabel(0)).toBe("Reply");
    expect(replyLabel(1)).toBe("1 reply");
    expect(replyLabel(12)).toBe("12 replies");
  });

  it("covers a review while you're partway through the book", () => {
    expect(reviewShieldText("41%", "Maya", true)).toBe("You're 41% through this one. Maya's review and its replies wait until you finish.");
    expect(reviewShieldText("41%", "Maya", false)).toBe("You're 41% through this one. The replies wait until you finish.");
    expect(reviewWaitsText("Maya")).toBe("You're reading this together. What Maya thought opens when you finish too.");
  });

  it("puts the database's refusals in words", () => {
    expect(replyError("review_reply_rate_limit")).toBe("You've written a lot of replies today. Try again tomorrow.");
    expect(replyError("review not found")).toBe("That review isn't there anymore.");
    expect(replyError('new row violates check constraint "review_replies_body_length"')).toBe("Replies can be 1000 characters at most.");
    expect(replyError(undefined)).toBe("Couldn't post your reply. Try again.");
  });
});

describe("cards from the database", () => {
  const row = {
    id: "c1",
    user: { id: "u1", username: "maya", display_name: "Maya", avatar_url: null },
    book: { id: "b1", title: "Piranesi", authors: ["Susanna Clarke"], cover_url: null },
    status: "finished",
    rating: "9",
    review: null,
    review_has_spoilers: false,
    moods: null,
    pace: null,
    finished_on: null,
    at: "2026-12-11T09:00:00Z",
    waits: false,
    my_percent: "41.50",
    cheers: null,
    reply_count: "2",
    last_reply: null,
  };

  it("reads numbers that arrive as text and fills in what is empty", () => {
    expect(parseReviewCard(row)).toMatchObject({ rating: 9, my_percent: 41.5, moods: [], cheers: [], reply_count: 2, waits: false });
  });

  it("drops a card whose reader or book didn't come with it", () => {
    expect(parseReviewCards([row, { ...row, user: null }, { ...row, book: null }, null, "x"])).toHaveLength(1);
    expect(parseReviewCards(null)).toEqual([]);
  });
});
