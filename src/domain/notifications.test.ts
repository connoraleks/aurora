import { describe, expect, it } from "vitest";
import { DEFAULT_NOTIFY_PREFS, categoryOf, describeNotification, newForYouRows, notifyPrefs, shortAge, wants } from "./notifications";

const base = { club_id: "c1", subject_id: null };

describe("describeNotification", () => {
  it("a finish-by reminder says behind, or time to start when the book isn't started", () => {
    const data = { book_id: "b1", book_title: "Kite Season", finish_by: "2027-01-10", per_day: 20, per_day_unit: "pages" as const };
    expect(describeNotification({ ...base, club_id: null, kind: "finish_behind", data: { ...data, started: true } })).toEqual({
      title: "You're a little behind in Kite Season",
      body: "20 pages a day gets you there by January 10.",
      href: "/books/b1#finish",
    });
    expect(describeNotification({ ...base, club_id: null, kind: "finish_behind", data }).title).toBe("You're a little behind in Kite Season");
    expect(describeNotification({ ...base, club_id: null, kind: "finish_behind", data: { ...data, started: false } }).title).toBe("Time to start Kite Season");
  });
  it("a club's book says when to finish it by once it starts", () => {
    const data = { club_name: "Inklings", book_id: "b1", club_book_id: "cb1", book_title: "Dune", from_vote: false, finish_by: "2027-01-31" };
    expect(describeNotification({ ...base, kind: "club_read", data: { ...data, status: "current" } })).toMatchObject({
      title: "Inklings is now reading Dune",
      body: "Finish by January 31",
    });
    expect(describeNotification({ ...base, kind: "club_read", data: { ...data, status: "upcoming" } }).body).toBeNull();
  });
  it("describes replies and cheers on a review, and a friend's new review", () => {
    const base = { club_id: null, subject_id: "ub1" };
    const data = { actor_name: "Sam", actor_ids: ["sam"], user_book_id: "ub1", book_title: "Piranesi", part: "review", reviewer_id: "maya", reviewer_name: "Maya", snippet: "Same here" };
    expect(describeNotification({ ...base, kind: "review_reply", data: { ...data, yours: true } })).toEqual({
      title: "Sam replied to your review of Piranesi",
      body: "Same here",
      href: "/reviews/ub1",
    });
    expect(describeNotification({ ...base, kind: "review_reply", data: { ...data, yours: true, part: "finish", actor_ids: ["sam", "jo", "ana"], count: 3 } })).toEqual({
      title: "Sam and 2 others replied to your finish of Piranesi",
      body: null,
      href: "/reviews/ub1",
    });
    // Somebody else who wrote in the thread hears whose review it is.
    expect(describeNotification({ ...base, kind: "review_reply", data: { ...data, yours: false } }).title).toBe("Sam also replied to Maya's review of Piranesi");
    expect(describeNotification({ ...base, kind: "review_reply", data: { ...data, yours: false, actor_name: "Maya", actor_ids: ["maya"] } }).title).toBe("Maya replied on their review of Piranesi");
    expect(describeNotification({ ...base, kind: "cheer", data: { actor_name: "Sam", emoji: "fire", user_book_id: "ub1", book_title: "Piranesi", part: "rating" } })).toEqual({
      title: "🔥 Sam cheered your rating of Piranesi",
      body: null,
      href: "/reviews/ub1",
    });
    expect(describeNotification({ ...base, kind: "friend_review", data: { actor_name: "Maya", user_book_id: "ub1", book_title: "Piranesi" } })).toEqual({
      title: "Maya reviewed Piranesi",
      body: null,
      href: "/reviews/ub1",
    });
    expect(describeNotification({ ...base, kind: "friend_review", data: { actor_name: "Maya", user_book_id: "ub2", book_title: "Babel", count: 3 } })).toEqual({
      title: "Maya reviewed 3 books",
      body: null,
      href: "/friends#activity",
    });
    expect(categoryOf("review_reply")).toBe("replies");
    expect(categoryOf("friend_review")).toBe("reviews");
    // Off until somebody asks for it.
    expect(wants(DEFAULT_NOTIFY_PREFS, "friend_review", "push")).toBe(false);
    expect(wants(DEFAULT_NOTIFY_PREFS, "review_reply", "push")).toBe(true);
  });

  it("describes replies, cheers, suggestions and copies of a shelf", () => {
    const base = { club_id: null, subject_id: "s1" };
    const data = { actor_name: "Jo", actor_ids: ["jo"], collection_id: "s1", shelf_name: "Cozy fantasy for beginners", owner_id: "priya", owner_name: "Priya", snippet: "Legends & Lattes at number 1, correct." };
    expect(describeNotification({ ...base, kind: "shelf_reply", data: { ...data, yours: true } })).toEqual({
      title: "Jo replied on your shelf Cozy fantasy for beginners",
      body: "Legends & Lattes at number 1, correct.",
      href: "/shelves/s1#replies",
    });
    expect(describeNotification({ ...base, kind: "shelf_reply", data: { ...data, yours: true, actor_ids: ["jo", "sam"], count: 2 } })).toEqual({
      title: "Jo and 1 other replied on your shelf Cozy fantasy for beginners",
      body: null,
      href: "/shelves/s1#replies",
    });
    // Somebody else who wrote in the thread hears whose shelf it is.
    expect(describeNotification({ ...base, kind: "shelf_reply", data: { ...data, yours: false } }).title).toBe("Jo also replied on Priya's shelf Cozy fantasy for beginners");
    expect(describeNotification({ ...base, kind: "shelf_reply", data: { ...data, yours: false, actor_name: "Priya", actor_ids: ["priya"] } }).title).toBe("Priya replied on their shelf Cozy fantasy for beginners");

    const suggestion = { actor_name: "Sam", actor_ids: ["sam"], collection_id: "s1", shelf_name: "Cozy fantasy for beginners", book_id: "b1", book_title: "The Goblin Emperor" };
    expect(describeNotification({ ...base, kind: "shelf_suggestion", data: { ...suggestion, snippet: "All kindness and court gossip." } })).toEqual({
      title: "Sam suggested a book for your shelf Cozy fantasy for beginners",
      body: "The Goblin Emperor. All kindness and court gossip.",
      href: "/shelves/s1#suggestions",
    });
    expect(describeNotification({ ...base, kind: "shelf_suggestion", data: suggestion }).body).toBe("The Goblin Emperor");
    expect(describeNotification({ ...base, kind: "shelf_suggestion", data: { ...suggestion, count: 2 } })).toEqual({
      title: "Sam suggested 2 books for your shelf Cozy fantasy for beginners",
      body: null,
      href: "/shelves/s1#suggestions",
    });
    expect(describeNotification({ ...base, kind: "shelf_suggestion", data: { ...suggestion, count: 3, actor_ids: ["sam", "jo"] } }).title).toBe("Sam and 1 other suggested books for your shelf Cozy fantasy for beginners");

    const added = { actor_name: "Priya", collection_id: "s1", shelf_name: "Cozy fantasy for beginners", book_id: "b1", book_title: "The Goblin Emperor" };
    expect(describeNotification({ ...base, kind: "shelf_suggestion_added", data: { ...added, number: 4 } })).toEqual({
      title: "Priya added your suggestion to Cozy fantasy for beginners",
      body: "The Goblin Emperor is number 4.",
      href: "/shelves/s1",
    });
    // A shelf without numbers.
    expect(describeNotification({ ...base, kind: "shelf_suggestion_added", data: { ...added, number: null } }).body).toBe("The Goblin Emperor is on the shelf now.");

    expect(describeNotification({ ...base, kind: "shelf_copied", data: { actor_name: "Maya", collection_id: "s1", shelf_name: "Cozy fantasy for beginners" } })).toEqual({
      title: "Maya saved a copy of your shelf Cozy fantasy for beginners",
      body: null,
      href: "/shelves/s1",
    });
    expect(describeNotification({ ...base, kind: "shelf_copied", data: { actor_name: "Maya", actor_ids: ["maya", "jo", "sam"], count: 3, collection_id: "s1", shelf_name: "Cozy" } }).title).toBe("Maya and 2 others saved a copy of your shelf Cozy");
    expect(describeNotification({ ...base, kind: "cheer", data: { actor_name: "Jo", emoji: "clap", collection_id: "s1", shelf_name: "Cozy fantasy for beginners" } })).toEqual({
      title: "👏 Jo cheered your shelf Cozy fantasy for beginners",
      body: null,
      href: "/shelves/s1",
    });
    expect(describeNotification({ club_id: null, subject_id: null, kind: "report", data: { subject_type: "shelf_reply" } }).title).toBe("New report about a reply under a shelf");
    expect(describeNotification({ club_id: null, subject_id: null, kind: "report", data: { subject_type: "shelf" } }).title).toBe("New report about a shelf");

    expect(categoryOf("shelf_reply")).toBe("replies");
    expect(categoryOf("shelf_suggestion")).toBe("friends");
    expect(categoryOf("shelf_suggestion_added")).toBe("friends");
    expect(categoryOf("shelf_copied")).toBe("friends");
  });

  it("describes what friends send through a book", () => {
    const base = { club_id: null, subject_id: "n1" };
    expect(describeNotification({ ...base, kind: "recommendation", data: { actor_name: "Sam", book_id: "b1", book_title: "Piranesi", snippet: "You'll love it" } })).toEqual({
      title: "Sam thinks you'd like Piranesi",
      body: "You'll love it",
      href: "/books/b1#friends",
    });
    const waiting = describeNotification({ ...base, kind: "spot_note", data: { actor_name: "Sam", book_id: "b1", book_title: "Piranesi", percent: "45.00" } });
    expect(waiting).toEqual({ title: "Sam left you a note in Piranesi", body: "It opens when you reach 45%.", href: "/books/b1#friends" });
    expect(describeNotification({ ...base, kind: "spot_note_reached", data: { actor_name: "Sam", book_id: "b1", book_title: "Piranesi", snippet: "THE STATUES" } }).title).toBe("You reached Sam's note in Piranesi");
    expect(describeNotification({ ...base, kind: "buddy_invite", data: { actor_name: "Sam", book_title: "Dune" } }).href).toBe("/buddy-reads/n1");
    expect(describeNotification({ ...base, kind: "buddy_joined", data: { actor_name: "Sam", book_title: "Dune", actor_ids: ["a", "b"] } }).title).toBe("Sam and 1 other joined your buddy read of Dune");
    expect(describeNotification({ ...base, kind: "buddy_week", data: { book_title: "Dune", label: "Chapters 6–10", week: 2, weeks: 4, ends_on: "2027-01-18" } })).toEqual({
      title: "Week 2 of 4 starts in your buddy read of Dune",
      body: "Chapters 6–10, by Mon, Jan 18.",
      href: "/buddy-reads/n1",
    });
    for (const k of ["recommendation", "recommendation_added", "spot_note", "spot_note_reached", "buddy_invite", "buddy_joined", "buddy_week"]) expect(categoryOf(k)).toBe("friends");
  });

  it("describes lending from both sides, and links each to their own part of the book", () => {
    const say = (kind: string, data: object) => describeNotification({ club_id: null, subject_id: "l1", kind, data: { actor_name: "Priya", book_id: "b1", book_title: "Dune", ...data } });
    expect(say("loan_request", { snippet: "For the train" })).toEqual({ title: "Priya would like to borrow Dune", body: "“For the train”", href: "/books/b1#lend" });
    expect(say("loan_lent", { due_on: "2027-01-09" })).toEqual({ title: "Priya is lending you Dune", body: "It goes back by January 9.", href: "/books/b1" });
    expect(say("loan_lent", {}).body).toBe("There's no return date.");
    expect(say("loan_asked_back", {})).toEqual({ title: "Priya would like Dune back", body: "Give it back when you next see each other.", href: "/books/b1" });
    expect(say("loan_due", { due_on: "2027-01-09" })).toEqual({ title: "Dune goes back to Priya soon", body: "By January 9. Still reading? You can keep it two more weeks.", href: "/books/b1" });
    expect(say("loan_past_due", { due_on: "2027-01-09" })).toEqual({ title: "Priya still has Dune", body: "It was due back January 9.", href: "/books/b1#lend" });
    expect(say("loan_more_time", { due_on: "2027-01-23" })).toEqual({ title: "Priya is keeping Dune a little longer", body: "Now due back January 23. You can still ask for it back.", href: "/books/b1#lend" });
    expect(say("loan_returned", { next_name: "Leo" })).toEqual({ title: "Priya gave Dune back", body: "Leo is next on the waitlist.", href: "/books/b1#lend" });
    for (const k of ["loan_request", "loan_lent", "loan_asked_back", "loan_due", "loan_past_due", "loan_more_time", "loan_returned"]) expect(categoryOf(k)).toBe("friends");
  });

  it("words what a club lends, and leads to the book in its library", () => {
    const file = (kind: string, days?: number) => describeNotification({ kind, club_id: "c1", subject_id: "s", data: { actor_name: "Priya", book_id: "b1", book_title: "Dune", days } });
    expect(file("file_request", 3)).toEqual({ title: "Priya asks to borrow Dune for 3 days", body: "To read offline. You may not be able to open it until they're done.", href: "/clubs/c1/library?book=b1" });
    expect(file("file_lent", 1).title).toBe("Priya lent you Dune for 1 day");
    expect(file("file_asked_back").title).toBe("Priya would like Dune back");
    for (const k of ["file_request", "file_lent", "file_asked_back"]) expect(categoryOf(k)).toBe("friends");
  });

  it("links guestbook notes to your page and folds several signers", () => {
    const one = describeNotification({ club_id: null, subject_id: "g1", kind: "guestbook", data: { actor_name: "Sam", snippet: "Read Piranesi!", profile_username: "connor", count: 1, actor_ids: ["s"] } });
    expect(one).toEqual({ title: "Sam signed your guestbook", body: "Read Piranesi!", href: "/people/connor#guestbook" });
    const many = describeNotification({ club_id: null, subject_id: "g2", kind: "guestbook", data: { actor_name: "Ana", count: 3, actor_ids: ["s", "a"] } });
    expect(many.title).toBe("Ana and 1 other signed your guestbook");
    expect(categoryOf("guestbook")).toBe("friends");
  });

  it("folds discussion posts into one line", () => {
    const one = describeNotification({ ...base, kind: "discussion", data: { actor_name: "Ana", book_title: "Dune", club_name: "Owls", snippet: "So good", club_book_id: "b1", comment_id: "x", count: 1, actor_ids: ["a"] } });
    expect(one.title).toBe("Ana posted about Dune");
    expect(one.body).toBe("Owls: So good");
    expect(one.href).toBe("/clubs/c1/books/b1#comment-x");
    const many = describeNotification({ ...base, kind: "discussion", data: { actor_name: "Ben", book_title: "Dune", count: 4, actor_ids: ["a", "b", "c"], club_book_id: "b1" } });
    expect(many.title).toBe("Ben and 2 others posted about Dune");
    expect(many.href).toBe("/clubs/c1/books/b1");
    const same = describeNotification({ ...base, kind: "discussion", data: { actor_name: "Ben", book_title: "Dune", count: 3, actor_ids: ["b"] } });
    expect(same.title).toBe("Ben posted 3 times about Dune");
  });

  it("names the achievement a cheer was for", () => {
    const n = describeNotification({ ...base, kind: "cheer", data: { actor_name: "Ana", emoji: "party", achievement_key: "doorstopper", actor_ids: ["a"] } });
    expect(n.title).toBe("🎉 Ana cheered your Doorstopper stamp");
    expect(n.href).toBe("/friends#activity");
  });

  it("opens Social's friend activity, not the book or the friend's profile", () => {
    const n = describeNotification({
      ...base,
      kind: "cheer",
      data: {
        actor_name: "Gavin",
        username: "gavin",
        emoji: "clap",
        book_id: "b1",
        book_title: "Dune",
        actor_ids: ["g"],
      },
    });
    expect(n.title).toBe("👏 Gavin cheered your reading");
    expect(n.href).toBe("/friends#activity");
  });

  it("tells both sides of a duel", () => {
    const challenge = describeNotification({ ...base, club_id: null, kind: "duel_challenge", data: { actor_name: "Sam", metric: "days", length_days: 14 } });
    expect(challenge.title).toBe("Sam challenged you to a duel");
    expect(challenge.body).toBe("Most days read in two weeks. Accept or decline in Social.");
    expect(challenge.href).toBe("/friends/league");
    const accepted = describeNotification({ ...base, club_id: null, kind: "duel_accepted", data: { actor_name: "Sam", metric: "finish", book_title: "Dune" } });
    expect(accepted.body).toBe("First to finish Dune. It starts now.");
    const lost = describeNotification({ ...base, club_id: null, kind: "duel_result", data: { actor_name: "Sam", result: "lost" } });
    expect(lost.title).toBe("Your duel with Sam is over");
    expect(lost.body).toBe("Sam took this one. Rematch?");
    expect(describeNotification({ ...base, club_id: null, kind: "duel_result", data: { actor_name: "Sam", result: "won" } }).title).toBe("You won your duel with Sam");
    expect(categoryOf("duel_challenge")).toBe("friends");
  });

  it("says which quest a club completed", () => {
    const n = describeNotification({ ...base, kind: "club_quest", data: { club_name: "Night Owls", quest_kind: "pages", target: 900, month: "2026-12-01" } });
    expect(n.title).toBe("Night Owls completed a quest");
    expect(n.body).toBe("Read 900 pages together in December");
    expect(n.href).toBe("/clubs/c1");
    expect(categoryOf("club_quest")).toBe("clubs");
  });

  it("tells members about the club's yearly goal", () => {
    const set = describeNotification({ ...base, kind: "club_goal", data: { actor_name: "Ana", club_name: "Night Owls", goal_event: "set", year: 2027, goal_kind: "books", target: 60 } });
    expect(set.title).toBe("Ana set a 2027 goal for Night Owls");
    expect(set.body).toBe("60 books together in 2027. Everything you read counts.");
    expect(set.href).toBe("/clubs/c1/goal?year=2027");
    const reached = describeNotification({ ...base, kind: "club_goal", data: { club_name: "Night Owls", goal_event: "reached", year: 2027, goal_kind: "pages", target: 12000 } });
    expect(reached.title).toBe("Night Owls reached its 2027 goal");
    expect(reached.body).toBe("12,000 pages together in 2027. Well read, everyone.");
    expect(categoryOf("club_goal")).toBe("clubs");
  });

  it("tells someone they own a club now, and who handed it to them", () => {
    const handed = describeNotification({ ...base, kind: "club_owner", data: { actor_name: "Connor", club_name: "Night Owls" } });
    expect(handed.title).toBe("Connor made you the owner of Night Owls");
    expect(handed.body).toBe("You can choose its admins and change anything in Club settings.");
    expect(handed.href).toBe("/clubs/c1");
    // Inherited from someone who deleted their account: nobody to name.
    expect(describeNotification({ ...base, kind: "club_owner", data: { club_name: "Night Owls" } }).title).toBe("You're now the owner of Night Owls");
    expect(categoryOf("club_owner")).toBe("clubs");
  });

  it("masks strong language when the reader filters it", () => {
    const n = { ...base, kind: "reply", data: { actor_name: "Ana", book_title: "Dune", snippet: "holy shit" } };
    expect(describeNotification(n, { filterProfanity: true }).body).toBe("holy s•••");
    expect(describeNotification(n, { filterProfanity: false }).body).toBe("holy shit");
  });

  it("writes meeting times in the reader's zone, or the organiser's with its name", () => {
    const n = { ...base, kind: "meeting_new", data: { club_name: "Owls", title: "Wrap-up", meeting_id: "m1", starts_at: "2026-12-20T00:30:00Z", timezone: "America/New_York" } };
    expect(describeNotification(n, { timeZone: "Europe/London" }).body).toBe("Sun, Dec 20, 12:30 AM");
    expect(describeNotification(n).body).toMatch(/^Sat, Dec 19, 7:30 PM EST$/);
    expect(describeNotification(n).href).toBe("/clubs/c1/meetings/m1");
  });

  it("links friend notifications to the right place", () => {
    expect(describeNotification({ ...base, club_id: null, kind: "friend_request", data: { actor_name: "Jo" } }).href).toBe("/friends");
    expect(describeNotification({ ...base, club_id: null, kind: "friend_accepted", data: { actor_name: "Jo", username: "jo" } }).href).toBe("/people/jo");
    const invite = describeNotification({ ...base, kind: "club_invite", data: { actor_name: "Jo", club_name: "Night Owls" } });
    expect(invite.title).toBe("Jo invited you to join Night Owls");
    expect(invite.href).toBe("/clubs");
    expect(categoryOf("club_invite")).toBe("friends");
  });
});

describe("prefs", () => {
  it("fills in defaults and ignores junk", () => {
    const prefs = notifyPrefs({ cheers: { push: true }, replies: { email: "yes" }, bogus: 1 });
    expect(prefs.cheers.push).toBe(true);
    expect(prefs.replies.email).toBe(DEFAULT_NOTIFY_PREFS.replies.email);
    expect(wants(prefs, "meeting_reminder", "push")).toBe(true);
    expect(categoryOf("round_voting")).toBe("clubs");
    expect(notifyPrefs(null).cheers.push).toBe(false);
  });
});

it("says when an admin takes your nomination out, and when nominations are open again", () => {
  const n = { id: "1", kind: "nomination_removed", club_id: "c1", subject_id: "r1", read_at: null, created_at: "2026-12-13T12:00:00Z", updated_at: "2026-12-13T12:00:00Z" };
  const data = { actor_name: "Robin", book_title: "Glass Harbor", club_name: "Early Birds", round_title: "February pick", round_status: "nominating" };
  expect(describeNotification({ ...n, data })).toEqual({
    title: "Robin removed Glass Harbor from the vote in Early Birds",
    body: "You can nominate another book.",
    href: "/clubs/c1/vote",
  });
  expect(describeNotification({ ...n, data: { ...data, round_status: "voting" } }).body).toBe("February pick");
  expect(categoryOf("nomination_removed")).toBe("clubs");
  const again = { ...n, kind: "round_nominating", data: { club_name: "Early Birds", round_title: "February pick", nominations_per_member: 2, reopened: true } };
  expect(describeNotification(again).title).toBe("Nominations are open again in Early Birds");
});

it("gives short ages", () => {
  const now = Date.parse("2026-12-13T12:00:00Z");
  expect(shortAge("2026-12-13T11:59:40Z", now)).toBe("now");
  expect(shortAge("2026-12-13T10:00:00Z", now)).toBe("2h");
  expect(shortAge("2026-12-10T12:00:00Z", now)).toBe("3d");
});

describe("reports for the people who run Book Worms", () => {
  it("always pushes and emails, whatever the settings", () => {
    const off = notifyPrefs({ clubs: { push: false, email: false } });
    expect(wants(off, "report", "push")).toBe(true);
    expect(wants(off, "report", "email")).toBe(true);
  });

  it("points at the inbox and names the reason", () => {
    const one = describeNotification({ kind: "report", club_id: null, subject_id: null, data: { count: 1, reason: "hate", subject_type: "comment" } });
    expect(one).toEqual({ title: "New report about a comment", body: "Reason: Hate speech. Review it within 24 hours.", href: "/reports" });
    const many = describeNotification({ kind: "report", club_id: null, subject_id: null, data: { count: 3, reason: "spam", subject_type: "user" } });
    expect(many.title).toBe("3 new reports to review");
  });
});

describe("feedback for the people who run Book Worms", () => {
  it("pushes but never emails, whatever the settings", () => {
    const off = notifyPrefs({});
    expect(wants(off, "feedback", "push")).toBe(true);
    expect(wants(off, "feedback", "email")).toBe(false);
  });

  it("quotes a single note and counts several", () => {
    const one = describeNotification({ kind: "feedback", club_id: null, subject_id: null, data: { count: 1, platform: "ios", snippet: "Love it" } });
    expect(one).toEqual({ title: "New feedback from the iPhone app", body: "“Love it”", href: "/reports#feedback" });
    const android = describeNotification({ kind: "feedback", club_id: null, subject_id: null, data: { count: 1, platform: "android" } });
    expect(android.title).toBe("New feedback from the Android app");
    const many = describeNotification({ kind: "feedback", club_id: null, subject_id: null, data: { count: 4, platform: "web" } });
    expect(many.title).toBe("4 new feedback notes");
  });
});

describe("newForYouRows", () => {
  const rows = [
    { id: 1, kind: "cheer", read_at: null },
    { id: 2, kind: "reply", read_at: null },
    { id: 3, kind: "cheer", read_at: null },
    { id: 4, kind: "friend_request", read_at: "2026-12-15T10:00:00Z" },
  ];
  it("leaves out cheers while Home's cheers line shows them, so they aren't listed twice", () => {
    expect(newForYouRows(rows, true).map((n) => n.id)).toEqual([2]);
  });
  it("keeps cheers when the line is empty, and never lists read ones", () => {
    expect(newForYouRows(rows, false).map((n) => n.id)).toEqual([1, 2, 3]);
  });
});

describe("messages", () => {
  const data = { actor_name: "Ana", club_name: "Night Owls", snippet: "see you there" };
  const say = (kind: string, d: object = data) => describeNotification({ kind, club_id: null, subject_id: "c1", data: d });

  it("name who wrote and where, and open the conversation", () => {
    expect(say("message")).toEqual({ title: "Ana", body: "see you there", href: "/messages/c1" });
    expect(say("club_message").title).toBe("Ana in Night Owls");
    expect(say("message_reply").title).toBe("Ana replied to you in Night Owls");
  });

  it("carry no words when they're about a book", () => {
    expect(say("message", { actor_name: "Ana" }).body).toBe("Sent a message about a book");
  });

  it("mask what the reader filters", () => {
    expect(say("message", { ...data, snippet: "oh shit" }).body).toBe("oh s•••");
  });

  it("have their own switch, and never go by email", () => {
    expect(categoryOf("club_message")).toBe("messages");
    const prefs = notifyPrefs({ messages: { push: false, email: true } });
    expect(wants(prefs, "message", "push")).toBe(false);
    expect(wants(prefs, "message", "email")).toBe(false);
    expect(wants(notifyPrefs({}), "message", "push")).toBe(true);
  });
});
