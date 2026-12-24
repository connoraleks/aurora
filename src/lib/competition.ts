import "server-only";

import type { DuelRow, LeagueRow, QuestRow } from "@/domain/competition";
import type { PersonSummary } from "@/lib/data";
import { SHOWN_COVER } from "@/lib/shown-book";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

const PERSON = "id, username, display_name, avatar_url";

type Supabase = Awaited<ReturnType<typeof createClient>>;

async function peopleById(supabase: Supabase, ids: string[]): Promise<Map<string, PersonSummary>> {
  const unique = [...new Set(ids)];
  if (unique.length === 0) return new Map();
  const { data } = await supabase.from("profiles").select(PERSON).in("id", unique);
  return new Map(((data ?? []) as PersonSummary[]).map((p) => [p.id, p]));
}

export interface League {
  joined: boolean;
  weekStart: string | null;
  rows: (LeagueRow & { person: PersonSummary })[];
}

/** Whether you're in the weekly friend league (user_settings.league_joined_at). */
export async function getLeagueJoined(): Promise<boolean> {
  const viewer = await getViewer();
  if (!viewer) return false;
  const supabase = await createClient();
  const { data } = await supabase.from("user_settings").select("league_joined_at").eq("user_id", viewer.id).maybeSingle();
  return Boolean((data as { league_joined_at: string | null } | null)?.league_joined_at);
}

/** Your league board for this week, or `weeksAgo` weeks back. Empty until you join. */
export async function getLeague(weeksAgo = 0): Promise<League> {
  const viewer = await getViewer();
  if (!viewer) return { joined: false, weekStart: null, rows: [] };
  const supabase = await createClient();
  const [joined, board] = await Promise.all([
    getLeagueJoined(),
    supabase.rpc("friend_league", { p_tz: await getViewerTimeZone(), p_weeks_ago: weeksAgo }),
  ]);
  const raw = ((board.data ?? []) as LeagueRow[]).map((r) => ({
    ...r,
    pages: Number(r.pages),
    finishes: Number(r.finishes),
    days: Number(r.days),
    points: Number(r.points),
    rank: Number(r.rank),
    days_rank: Number(r.days_rank),
  }));
  const people = await peopleById(supabase, raw.map((r) => r.user_id));
  const rows = raw.flatMap((r) => {
    const person = people.get(r.user_id);
    return person ? [{ ...r, person }] : [];
  });
  return { joined, weekStart: raw[0]?.week_start ?? null, rows };
}

export interface Duel extends DuelRow {
  challenger: PersonSummary;
  opponent: PersonSummary;
  book: { id: string; title: string; authors: string[]; cover_url: string | null } | null;
}

/** Your duels: invitations, the ones running (with the score so far) and the last month's results. */
export async function getMyDuels(): Promise<Duel[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data } = await supabase.rpc("my_duels");
  const rows = ((data ?? []) as DuelRow[]).map((d) => ({
    ...d,
    challenger_score: d.challenger_score === null ? null : Number(d.challenger_score),
    opponent_score: d.opponent_score === null ? null : Number(d.opponent_score),
  }));
  if (rows.length === 0) return [];
  const bookIds = [...new Set(rows.flatMap((d) => (d.book_id ? [d.book_id] : [])))];
  const [people, books] = await Promise.all([
    peopleById(supabase, rows.flatMap((d) => [d.challenger_id, d.opponent_id])),
    bookIds.length ? supabase.from("books").select(`id, title, authors, ${SHOWN_COVER}`).in("id", bookIds) : Promise.resolve({ data: [] }),
  ]);
  const bookById = new Map(((books.data ?? []) as NonNullable<Duel["book"]>[]).map((b) => [b.id, b]));
  return rows.flatMap((d) => {
    const challenger = people.get(d.challenger_id);
    const opponent = people.get(d.opponent_id);
    return challenger && opponent ? [{ ...d, challenger, opponent, book: d.book_id ? (bookById.get(d.book_id) ?? null) : null }] : [];
  });
}

/** A club's quests: the ones running first, then the ones it completed (its seals). */
export async function getClubQuests(clubId: string): Promise<QuestRow[]> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("club_quests", { p_club: clubId });
  return ((data ?? []) as QuestRow[]).map((q) => ({
    ...q,
    target: Number(q.target),
    progress: Number(q.progress),
    participants: Number(q.participants),
    my_pages: q.my_pages === null ? null : Number(q.my_pages),
  }));
}
