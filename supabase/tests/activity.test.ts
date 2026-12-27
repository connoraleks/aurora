import { afterAll, beforeAll, describe, expect, it } from "vitest";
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
