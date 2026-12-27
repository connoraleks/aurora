import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  CLUB_SHARE,
  MEMBERS_SHARE,
  SHOWING_JOIN,
  SHOWING_OPEN,
  SHOWING_COVERS,
  clubShareProblem,
  clubShowingCard,
  parseClubShowing,
  sharesOn,
  showingHeading,
  showingLine,
  showingPath,
  showingPreview,
  showingRest,
  type ClubShowing,
} from "./club-showing";

const row = (title: string, extra: Record<string, unknown> = {}) => ({ id: title.toLowerCase().replace(/\s/g, "-"), title, authors: ["Noor Haddad"], cover_url: null, page_count: null, subjects: [], comic_kind: null, ...extra });
const showing = (stage: string, titles: string[], extra: Record<string, unknown> = {}): ClubShowing =>
  parseClubShowing({ stage, title: stage === "up_next" ? null : "February pick", total: titles.length, books: titles.map((t) => row(t)), can_share: true, ...extra })!;

describe("what the database sends", () => {
  it("is read carefully", () => {
    expect(parseClubShowing(null)).toBeNull();
    expect(parseClubShowing({ stage: "closed", books: [] })).toBeNull();
    const read = parseClubShowing({ stage: "voting", title: "February pick", total: 3, books: [row("Night Ferry", { page_count: 256, subjects: ["mystery"] }), { nope: 1 }] })!;
    expect(read).toMatchObject({ stage: "voting", roundTitle: "February pick", total: 3, canShare: false });
    expect(read.books).toEqual([{ id: "night-ferry", title: "Night Ferry", authors: ["Noor Haddad"], cover_url: null, facts: "Mystery · 256 pages" }]);
  });

  it("says only what the catalog knows about a book", () => {
    const facts = (extra: Record<string, unknown>) => parseClubShowing({ stage: "voting", total: 1, books: [row("X", extra)] })!.books[0].facts;
    expect(facts({ page_count: 1200 })).toBe("1,200 pages");
    expect(facts({ comic_kind: "graphic_novel" })).toBe("Graphic novels");
    expect(facts({})).toBe("");
  });
});

describe("the Share button", () => {
  it("is with the round while there is one, else on Up next", () => {
    expect(sharesOn("vote", showing("voting", ["A"]))).toBe(true);
    expect(sharesOn("vote", showing("nominating", ["A"]))).toBe(true);
    expect(sharesOn("up_next", showing("voting", ["A"]))).toBe(false);
    expect(sharesOn("up_next", showing("up_next", ["A"]))).toBe(true);
    expect(sharesOn("vote", showing("up_next", ["A"]))).toBe(false);
  });

  it("isn't there with nothing to show, or for someone who may not share", () => {
    expect(sharesOn("vote", showing("nominating", []))).toBe(false);
    expect(sharesOn("vote", showing("voting", ["A"], { can_share: false }))).toBe(false);
    expect(sharesOn("vote", null)).toBe(false);
  });

  it("explains a refusal", () => {
    expect(clubShareProblem("club_share_not_allowed")).toMatch(/Only the owner and admins/);
    expect(clubShareProblem("fetch failed")).toMatch(/Check your connection/);
  });
});

describe("the page's words", () => {
  it("follow the club", () => {
    expect(showingHeading("The Night Owls", { stage: "voting" })).toBe("Vote on our next book");
    expect(showingLine(showing("voting", ["A", "B"]))).toBe("February pick is open now. Join to rank these.");
    expect(showingHeading("The Night Owls", { stage: "nominating" })).toBe("Help choose our next book");
    expect(showingLine(showing("nominating", ["A", "B"]))).toBe("2 books so far. Add yours before voting opens.");
    expect(showingLine(showing("nominating", []))).toBe("Nothing suggested yet. Yours could be the first.");
    expect(showingHeading("The Night Owls", { stage: "up_next" })).toBe("Up next for The Night Owls");
    expect(showingLine(showing("up_next", ["Night Ferry"]))).toBe("Night Ferry is next.");
    expect(showingLine(showing("up_next", ["Night Ferry", "Salt & Signal"]))).toBe("Night Ferry is next, then Salt & Signal.");
  });

  it("say how many more there are", () => {
    expect(showingRest(showing("voting", ["A"]))).toBeNull();
    expect(showingRest({ ...showing("voting", ["A"]), total: 2 })).toBe("1 more book once you join.");
  });

  it("land on the vote while there is one", () => {
    expect(showingPath("c1", { stage: "voting" })).toBe("/clubs/c1/vote");
    expect(showingPath("c1", { stage: "nominating" })).toBe("/clubs/c1/vote");
    expect(showingPath("c1", { stage: "up_next" })).toBe("/clubs/c1");
    expect(showingPath("c1", null)).toBe("/clubs/c1");
  });
});

describe("what a chat shows beside the link", () => {
  it("names the books when there are a few, and counts them when there are many", () => {
    expect(showingPreview("The Night Owls", showing("voting", ["The Tidewater Almanac", "Ember Season", "Night Ferry"]))).toEqual({
      title: "Vote on The Night Owls' next book",
      description: "The Tidewater Almanac, Ember Season or Night Ferry? Join the club to vote.",
    });
    expect(showingPreview("Tuesday Readers Club", showing("voting", ["A", "B", "C", "D", "E", "F"])).description).toBe("A, B and 4 more. Join the club to vote.");
    expect(showingPreview("Book Club", showing("nominating", ["A"]))).toEqual({ title: "Help choose Book Club's next book", description: "1 book so far. Add yours before voting opens. Join the club to suggest one." });
    expect(showingPreview("Book Club", showing("up_next", ["A"])).description).toBe("A is next. Join the club to read along.");
  });
});

describe("the picture", () => {
  it("has the club, the books and where to go", () => {
    const card = clubShowingCard("The Night Owls", null, showing("voting", ["A", "B"]))!;
    expect(card).toEqual({
      clubName: "The Night Owls",
      look: null,
      title: "Help us pick our next book",
      books: [{ title: "A", coverUrl: null }, { title: "B", coverUrl: null }],
      more: null,
      address: "Join and vote at bookworms.live",
    });
  });

  it("counts the books it has no room for, and isn't made with none", () => {
    const many = Array.from({ length: 11 }, (_, i) => `Book ${i}`);
    const card = clubShowingCard("Owls", null, showing("nominating", many))!;
    expect(card.books).toHaveLength(SHOWING_COVERS);
    expect(card.more).toBe("and 3 more");
    expect(clubShowingCard("Owls", null, showing("up_next", []))).toBeNull();
    expect(clubShowingCard("Owls", null, null)).toBeNull();
  });
});

describe("the iPhone app's copy", () => {
  const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/ClubShowing.swift"), "utf8");
  it("says the same things", () => {
    // `on` and `off` are the website's alone: the app's switch says it by itself.
    const { title, body, label, problem } = MEMBERS_SHARE;
    for (const line of [...Object.values(CLUB_SHARE), title, body, label, problem, ...Object.values(SHOWING_JOIN), ...Object.values(SHOWING_OPEN)]) expect(swift).toContain(`"${line}"`);
  });
});
