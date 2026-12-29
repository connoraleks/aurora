import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let alice: string;
let bob: string;
let outsider: string;
let clubId: string;
const books: Record<string, string> = {};

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("owner@example.com");
  alice = await db.createUser("alice@example.com");
  bob = await db.createUser("bob@example.com");
  outsider = await db.createUser("outsider@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Readers') as id"))[0].id);
  const code = await db.as(owner, async (q) =>
    (await q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 5) returning code", [clubId]))[0].code,
  );
  for (const u of [alice, bob]) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
  for (const title of ["Alpha", "Beta", "Gamma"]) {
    books[title] = await db.as(owner, async (q) =>
      (await q<{ id: string }>("select public.upsert_book($1) as id", [title]))[0].id,
    );
  }
});

afterAll(async () => {
  await db?.close();
});

describe("book rounds", () => {
  it("runs nominate -> vote -> close with a Borda winner", async () => {
    await expect(
      db.as(alice, (q) => q("insert into public.book_rounds (club_id, title) values ($1, 'Next')", [clubId])),
    ).rejects.toThrow();
    const [round] = await db.as(owner, (q) =>
      q<{ id: string }>("insert into public.book_rounds (club_id, title, nominations_per_member) values ($1, 'January', 1) returning id", [clubId]),
    );

    const nominate = (u: string, book: string) =>
      db.as(u, async (q) =>
        (await q<{ id: string }>("insert into public.round_nominations (round_id, book_id) values ($1, $2) returning id", [round.id, book]))[0].id,
      );
    const a = await nominate(owner, books.Alpha);
    const b = await nominate(alice, books.Beta);
    const g = await nominate(bob, books.Gamma);
    // One nomination each.
    await expect(nominate(bob, books.Alpha)).rejects.toThrow();
    await expect(nominate(outsider, books.Alpha)).rejects.toThrow();

    // Voting isn't open yet.
    await expect(db.as(alice, (q) => q("insert into public.round_ballots (round_id, ranking) values ($1, $2)", [round.id, [b]]))).rejects.toThrow();
    await expect(db.as(alice, (q) => q("select public.advance_round($1)", [round.id]))).rejects.toThrow();
    await db.as(owner, (q) => q("select public.advance_round($1)", [round.id]));
    // Nominations are closed now.
    await expect(db.as(owner, (q) => q("insert into public.round_nominations (round_id, book_id) values ($1, $2)", [round.id, books.Alpha]))).rejects.toThrow();

    const vote = (u: string, ranking: string[]) =>
      db.as(u, (q) =>
        q("insert into public.round_ballots (round_id, ranking) values ($1, $2) on conflict (round_id, user_id) do update set ranking = excluded.ranking", [round.id, ranking]),
      );
    await expect(vote(alice, [b, b])).rejects.toThrow();
    await expect(vote(outsider, [a])).rejects.toThrow();
    await vote(owner, [a, b, g]); // A3 B2 G1
    await vote(alice, [b, g, a]); // B3 G2 A1
    await vote(bob, [g, a]); // G3 A2 (B unranked)
    await vote(bob, [b, a]); // changed mind: B3 A2
    // Totals: A 3+1+2=6, B 2+3+3=8, G 1+2=3

    // Ballots are private and results hidden while voting.
    expect(await db.as(alice, (q) => q("select * from public.round_ballots where round_id = $1", [round.id]))).toHaveLength(1);
    expect(await db.as(alice, (q) => q("select * from public.round_results($1)", [round.id]))).toHaveLength(0);

    await db.as(owner, (q) => q("select public.advance_round($1)", [round.id]));
    const results = await db.as(alice, (q) =>
      q<{ book_id: string; points: string; first_place: string; ballots: string }>("select * from public.round_results($1)", [round.id]),
    );
    expect(results.map((r) => [r.book_id, Number(r.points)])).toEqual([
      [books.Beta, 8],
      [books.Alpha, 6],
      [books.Gamma, 3],
    ]);
    expect(Number(results[0].ballots)).toBe(3);

    const [clubBook] = await db.admin("select status from public.club_books where club_id = $1 and book_id = $2", [clubId, books.Beta]);
    expect(clubBook.status).toBe("current");
    expect(await db.as(outsider, (q) => q("select * from public.round_results($1)", [round.id]))).toHaveLength(0);
  });
});

describe("a tied vote", () => {
  /** A closed round: the books' titles in the order nominated, then each ballot, best first. */
  const count = async (titles: string[], ballots: string[][], before?: (round: string) => Promise<unknown>) => {
    const [round] = await db.as(owner, (q) =>
      q<{ id: string }>("insert into public.book_rounds (club_id, title, nominations_per_member) values ($1, 'Tie', 3) returning id", [clubId]),
    );
    const ids: Record<string, string> = {};
    for (const t of titles) {
      const [n] = await db.as(owner, (q) =>
        q<{ id: string }>("insert into public.round_nominations (round_id, book_id) values ($1, $2) returning id", [round.id, books[t]]),
      );
      ids[t] = n.id;
    }
    await db.as(owner, (q) => q("select public.advance_round($1)", [round.id]));
    for (const [i, ballot] of ballots.entries()) {
      await db.as([owner, alice, bob][i], (q) =>
        q("insert into public.round_ballots (round_id, ranking) values ($1, $2)", [round.id, ballot.map((t) => ids[t])]),
      );
    }
    await db.as(owner, (q) => q("select public.advance_round($1)", [round.id]));
    await before?.(round.id);
    const rows = await db.as(alice, (q) =>
      q<{ book_id: string; points: string; first_place: string; lowest_place: string }>("select * from public.round_results($1)", [round.id]),
    );
    const [{ winner_book_id }] = await db.admin("select winner_book_id from public.book_rounds where id = $1", [round.id]);
    await db.admin("delete from public.book_rounds where id = $1", [round.id]);
    await db.admin("delete from public.club_books where club_id = $1 and status = 'upcoming'", [clubId]);
    const title = (id: string) => Object.keys(books).find((t) => books[t] === id);
    return {
      winner: title(winner_book_id as string),
      rows: rows.map((r) => [title(r.book_id), Number(r.points), Number(r.first_place), Number(r.lowest_place)]),
    };
  };

  it("goes to the book whose lowest ranking is better, over one with more 1st places", async () => {
    // Alpha a 1st and a 3rd, Beta two 2nds: the vote this rule comes from.
    expect(await count(["Alpha", "Beta", "Gamma"], [["Alpha", "Beta", "Gamma"], ["Gamma", "Beta", "Alpha"]])).toEqual({
      winner: "Beta",
      rows: [["Beta", 4, 0, 2], ["Alpha", 4, 1, 3], ["Gamma", 4, 1, 3]],
    });
  });

  it("counts a book left off a ballot as last on it", async () => {
    // Alpha two 1sts and left off once, Beta 2nd for everyone.
    expect(await count(["Alpha", "Beta", "Gamma"], [["Alpha", "Beta", "Gamma"], ["Alpha", "Beta", "Gamma"], ["Gamma", "Beta"]])).toEqual({
      winner: "Beta",
      rows: [["Beta", 6, 0, 2], ["Alpha", 6, 2, 3], ["Gamma", 5, 1, 3]],
    });
  });

  it("then goes by 1st places, then by who was nominated first", async () => {
    // Beta was nominated first, but Alpha has a 1st place.
    const { rows } = await count(["Beta", "Alpha", "Gamma"], [["Alpha", "Beta", "Gamma"], ["Gamma", "Beta", "Alpha"], ["Gamma"]]);
    expect(rows).toEqual([["Gamma", 7, 2, 3], ["Alpha", 4, 1, 3], ["Beta", 4, 0, 3]]);
    expect(await count(["Gamma", "Alpha"], [["Alpha", "Gamma"], ["Gamma", "Alpha"]])).toEqual({
      winner: "Gamma",
      rows: [["Gamma", 3, 1, 2], ["Alpha", 3, 1, 2]],
    });
  });

  it("leaves the winner of a round that has closed on top", async () => {
    const old = (round: string) => db.admin("update public.book_rounds set winner_book_id = $2 where id = $1", [round, books.Alpha]);
    expect(await count(["Alpha", "Beta", "Gamma"], [["Alpha", "Beta", "Gamma"], ["Gamma", "Beta", "Alpha"]], old)).toEqual({
      winner: "Alpha",
      rows: [["Alpha", 4, 1, 3], ["Beta", 4, 0, 2], ["Gamma", 4, 1, 3]],
    });
  });
});

describe("moving a round on", () => {
  const start = async (titles: string[]) => {
    const [round] = await db.as(owner, (q) =>
      q<{ id: string }>("insert into public.book_rounds (club_id, title, nominations_per_member) values ($1, 'Next', 3) returning id", [clubId]),
    );
    for (const t of titles) {
      await db.as(owner, (q) => q("insert into public.round_nominations (round_id, book_id) values ($1, $2)", [round.id, books[t]]));
    }
    return round.id;
  };
  const advance = async (round: string, from?: string) =>
    (await db.as(owner, (q) => q<{ s: string }>("select public.advance_round($1, $2) as s", [round, from ?? null])))[0].s;
  const cancel = (round: string) => db.admin("delete from public.book_rounds where id = $1", [round]);

  it("does nothing the second time Open voting is tapped", async () => {
    const round = await start(["Alpha"]);
    expect(await advance(round, "nominating")).toBe("voting");
    expect(await advance(round, "nominating")).toBe("voting");
    await cancel(round);
  });

  it("won't close a vote between several books before anyone has voted, from any app", async () => {
    const round = await start(["Alpha", "Gamma"]);
    await advance(round);
    await expect(advance(round)).rejects.toThrow(/nobody has voted/);
    await expect(advance(round, "voting")).rejects.toThrow(/nobody has voted/);
    const [still] = await db.admin("select status, winner_book_id from public.book_rounds where id = $1", [round]);
    expect(still).toEqual({ status: "voting", winner_book_id: null });
    await cancel(round);
  });

  it("closes on one book with no votes: an admin choosing it", async () => {
    const round = await start(["Gamma"]);
    await advance(round, "nominating");
    expect(await advance(round, "voting")).toBe("closed");
    const [closed] = await db.admin("select winner_book_id from public.book_rounds where id = $1", [round]);
    expect(closed.winner_book_id).toBe(books.Gamma);
  });
});

describe("a voter who leaves the club", () => {
  it("takes their vote out of the open round, and leaves closed ones alone", async () => {
    const [{ id: leaver }] = await db.admin<{ id: string }>("select id from public.profiles where id = $1", [outsider]);
    const join = () => db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [clubId, leaver]);
    const leave = () => db.as(leaver, (q) => q("delete from public.club_memberships where club_id = $1 and user_id = $2", [clubId, leaver]));
    const ballots = async (round: string) => (await db.admin("select 1 from public.round_ballots where round_id = $1", [round])).length;
    const voted = async () => {
      const [round] = await db.as(owner, (q) =>
        q<{ id: string }>("insert into public.book_rounds (club_id, title, nominations_per_member) values ($1, 'Leaving', 3) returning id", [clubId]),
      );
      const picks: string[] = [];
      for (const t of ["Alpha", "Gamma"]) {
        picks.push((await db.as(owner, (q) => q<{ id: string }>("insert into public.round_nominations (round_id, book_id) values ($1, $2) returning id", [round.id, books[t]])))[0].id);
      }
      await db.as(owner, (q) => q("select public.advance_round($1)", [round.id]));
      await db.as(leaver, (q) => q("insert into public.round_ballots (round_id, ranking) values ($1, $2)", [round.id, picks]));
      return round.id;
    };
    await join();
    const closed = await voted();
    await db.as(owner, (q) => q("select public.advance_round($1)", [closed]));
    const open = await voted();

    await leave();
    expect(await ballots(open)).toBe(0);
    expect(await ballots(closed)).toBe(1);
    // Nobody has voted, on the page and when it closes.
    await expect(db.as(owner, (q) => q("select public.advance_round($1)", [open]))).rejects.toThrow(/nobody has voted/);
    await db.admin("delete from public.book_rounds where id = any($1)", [[open, closed]]);
  });
});

describe("back to nominations", () => {
  type Note = { kind: string; data: Record<string, unknown> };
  const notes = (user: string, round: string) =>
    db.admin<Note>(
      "select kind, data from public.notifications where user_id = $1 and subject_id = $2 order by created_at",
      [user, round],
    );
  const start = async () => {
    const [round] = await db.as(owner, (q) =>
      q<{ id: string }>("insert into public.book_rounds (club_id, title, nominations_per_member) values ($1, 'Again', 3) returning id", [clubId]),
    );
    return round.id;
  };
  const nominate = async (user: string, round: string, title: string) =>
    (
      await db.as(user, (q) =>
        q<{ id: string }>("insert into public.round_nominations (round_id, book_id) values ($1, $2) returning id", [round, books[title]]),
      )
    )[0].id;
  const run = (user: string, fn: string, round: string) => db.as(user, (q) => q<{ s: unknown }>(`select public.${fn}($1) as s`, [round]));
  const cancel = (round: string) => db.admin("delete from public.book_rounds where id = $1", [round]);

  it("keeps the books, drops the votes, and says so to the club", async () => {
    const round = await start();
    const alpha = await nominate(alice, round, "Alpha");
    await run(owner, "advance_round", round);
    await db.as(bob, (q) => q("insert into public.round_ballots (round_id, ranking) values ($1, $2)", [round, [alpha]]));
    // Everyone in the club sees how many have voted, and nobody outside it.
    expect((await run(alice, "round_votes_in", round))[0].s).toBe(1);
    expect((await run(outsider, "round_votes_in", round))[0].s).toBe(0);

    await expect(run(alice, "reopen_nominations", round)).rejects.toThrow(/only club admins/);
    expect((await run(owner, "reopen_nominations", round))[0].s).toBe("nominating");
    // A second tap changes nothing.
    expect((await run(owner, "reopen_nominations", round))[0].s).toBe("nominating");
    expect((await run(alice, "round_votes_in", round))[0].s).toBe(0);
    await nominate(bob, round, "Gamma");

    // Only the latest step is waiting unread, not one row for each.
    const told = await notes(alice, round);
    expect(told.map((n) => n.kind)).toEqual(["round_nominating"]);
    expect(told[0].data.reopened).toBe(true);
    const lines = await db.admin<{ type: string }>(
      "select event ->> 'type' as type from public.messages where event ->> 'title' = 'Again' order by created_at",
    );
    expect(lines.map((l) => l.type)).toEqual(["nominating", "voting", "nominating"]);
    await cancel(round);
  });

  it("does nothing to a round that's closed", async () => {
    const round = await start();
    await nominate(owner, round, "Alpha");
    await run(owner, "advance_round", round);
    await run(owner, "advance_round", round);
    expect((await run(owner, "reopen_nominations", round))[0].s).toBe("closed");
    await cancel(round);
  });

  it("tells whoever nominated a book when an admin takes it out, and only then", async () => {
    const round = await start();
    const removed = async (user: string) => (await notes(user, round)).filter((n) => n.kind === "nomination_removed");
    const takeOut = (user: string, id: string) => db.as(user, (q) => q("delete from public.round_nominations where id = $1", [id]));

    await takeOut(owner, await nominate(alice, round, "Alpha"));
    const [note, ...rest] = await removed(alice);
    expect(rest).toHaveLength(0);
    expect(note.data).toMatchObject({ book_title: "Alpha", round_title: "Again", club_name: "Readers", round_status: "nominating" });

    // Withdrawing your own, and the round being canceled, say nothing.
    await takeOut(bob, await nominate(bob, round, "Beta"));
    await nominate(bob, round, "Gamma");
    await db.as(owner, (q) => q("delete from public.book_rounds where id = $1", [round]));
    expect(await removed(bob)).toHaveLength(0);
  });
});

describe("polls", () => {
  it("lets members create and vote, single choice replacing the old vote", async () => {
    const [poll] = await db.as(alice, (q) =>
      q<{ id: string }>("select public.create_poll($1, 'Snacks?', array['Chips', ' ', 'Cake', 'Fruit']) as id", [clubId]),
    );
    await expect(db.as(outsider, (q) => q("select public.create_poll($1, 'Hi', array['a','b'])", [clubId]))).rejects.toThrow();
    await expect(db.as(alice, (q) => q("select public.create_poll($1, 'One', array['a'])", [clubId]))).rejects.toThrow();

    const options = await db.as(bob, (q) =>
      q<{ id: string; label: string }>("select id, label from public.poll_options where poll_id = $1 order by position", [poll.id]),
    );
    expect(options.map((o) => o.label)).toEqual(["Chips", "Cake", "Fruit"]);

    await db.as(bob, (q) => q("insert into public.poll_votes (option_id) values ($1)", [options[0].id]));
    await db.as(bob, (q) => q("insert into public.poll_votes (option_id) values ($1)", [options[1].id]));
    const votes = await db.as(alice, (q) => q<{ option_id: string }>("select option_id from public.poll_votes where poll_id = $1", [poll.id]));
    expect(votes.map((v) => v.option_id)).toEqual([options[1].id]);
    await expect(db.as(outsider, (q) => q("insert into public.poll_votes (option_id) values ($1)", [options[0].id]))).rejects.toThrow();

    // Closing stops voting; only the creator or an admin can close it.
    await db.as(bob, (q) => q("update public.polls set closed_at = now() where id = $1", [poll.id]));
    const [stillOpen] = await db.admin("select closed_at from public.polls where id = $1", [poll.id]);
    expect(stillOpen.closed_at).toBeNull();
    await db.as(alice, (q) => q("update public.polls set closed_at = now() where id = $1", [poll.id]));
    await expect(db.as(bob, (q) => q("insert into public.poll_votes (option_id) values ($1)", [options[2].id]))).rejects.toThrow();
  });
});

describe("blocks", () => {
  it("lists only your own blocks, with names, for unblocking", async () => {
    await db.as(alice, (q) => q("insert into public.blocks (blocked_id) values ($1)", [bob]));
    const mine = await db.as(alice, (q) => q<{ id: string; username: string }>("select * from public.my_blocks()"));
    expect(mine.map((b) => b.id)).toEqual([bob]);
    expect(mine[0].username).toBeTruthy();
    // The profile itself stays hidden both ways.
    expect(await db.as(alice, (q) => q("select id from public.profiles where id = $1", [bob]))).toHaveLength(0);
    expect(await db.as(bob, (q) => q("select * from public.my_blocks()"))).toHaveLength(0);
    await expect(db.as(null, (q) => q("select * from public.my_blocks()"))).rejects.toThrow();
  });
});

describe("starting the club's next book", () => {
  type Note = { user_id: string; data: Record<string, unknown> };
  let club: string;
  const add = async (title: string, status: string) =>
    (await db.as(owner, (q) => q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, $3) returning id", [club, books[title], status])))[0].id;
  const start = (user: string | null, id: string, day: string | null = null) => db.as(user, (q) => q("select public.start_club_book($1, $2)", [id, day]));
  const shelf = async () =>
    Object.fromEntries((await db.admin<{ title: string; status: string }>("select b.title, cb.status from public.club_books cb join public.books b on b.id = cb.book_id where cb.club_id = $1", [club])).map((r) => [r.title, r.status]));
  const notes = (id: string) => db.admin<Note>("select user_id, data from public.notifications where subject_id = $1 and kind = 'club_read' order by created_at", [id]);
  const chat = () => db.admin<{ event: { type: string; title: string; status: string } }>("select m.event from public.messages m join public.conversations c on c.id = m.conversation_id where c.club_id = $1 and m.event ->> 'type' = 'book' order by m.created_at", [club]);

  beforeEach(async () => {
    club = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Starters', null) as id"))[0].id);
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [club, alice]);
  });

  it("ends the one being read, sets the day and tells everyone else once", async () => {
    await add("Alpha", "current");
    const beta = await add("Beta", "upcoming");
    expect((await notes(beta)).map((n) => n.data.status)).toEqual(["upcoming"]);

    await start(owner, beta, "2027-01-31");
    await start(owner, beta, "2027-02-28");
    expect(await shelf()).toEqual({ Alpha: "finished", Beta: "current" });
    const [row] = await db.admin("select finish_by::text, started_at is not null as started from public.club_books where id = $1", [beta]);
    expect(row).toEqual({ finish_by: "2027-01-31", started: true });
    // The unread "added to the reading list" gives way to it, and whoever started it isn't told.
    const told = await notes(beta);
    expect(told.map((n) => n.user_id)).toEqual([alice]);
    expect(told[0].data).toMatchObject({ status: "current", book_title: "Beta", finish_by: "2027-01-31", from_vote: false });
    expect((await chat()).map((m) => [m.event.title, m.event.status])).toEqual([["Alpha", "current"], ["Beta", "upcoming"], ["Beta", "current"]]);
  });

  it("is told the same way when an app from before this starts it in two steps", async () => {
    const alpha = await add("Alpha", "current");
    const beta = await add("Beta", "upcoming");
    await db.as(owner, (q) => q("update public.club_books set status = 'finished' where id = $1", [alpha]));
    await db.as(owner, (q) => q("update public.club_books set status = 'current' where id = $1", [beta]));
    expect((await notes(beta)).map((n) => n.data.status)).toEqual(["current"]);
    // Finishing a book is no news of its own.
    expect((await notes(alpha)).map((n) => n.data.status)).toEqual(["current"]);
  });

  it("is only for the club's admins", async () => {
    await add("Alpha", "current");
    const beta = await add("Beta", "upcoming");
    for (const user of [alice, outsider, null]) await expect(start(user, beta)).rejects.toThrow();
    expect(await shelf()).toEqual({ Alpha: "current", Beta: "upcoming" });
  });

  it("brings back a book the club has read when it wins, and says it won", async () => {
    const vote = async (title: string) => {
      const [round] = await db.as(owner, (q) => q<{ id: string }>("insert into public.book_rounds (club_id, title, nominations_per_member) values ($1, 'Again', 3) returning id", [club]));
      await db.as(owner, (q) => q("insert into public.round_nominations (round_id, book_id) values ($1, $2)", [round.id, books[title]]));
      await db.as(owner, (q) => q("select public.advance_round($1)", [round.id]));
      await db.as(owner, (q) => q("select public.advance_round($1)", [round.id]));
    };
    const alpha = await add("Alpha", "finished");
    await add("Beta", "current");
    await vote("Alpha");
    expect(await shelf()).toEqual({ Alpha: "upcoming", Beta: "current" });
    expect((await notes(alpha)).at(-1)!.data).toMatchObject({ status: "upcoming", from_vote: true });
    // Started right after the vote closed, it's news of its own.
    await start(owner, alpha);
    expect((await notes(alpha)).map((n) => [n.data.status, n.data.from_vote])).toEqual([["current", false]]);
    // The book being read stays as it is when it wins.
    await vote("Alpha");
    expect(await shelf()).toEqual({ Alpha: "current", Beta: "finished" });
  });
});
