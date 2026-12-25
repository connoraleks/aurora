import "server-only";

import { nextClubGoalYear, type ClubGoalRow, type ClubWithGoal } from "@/domain/club-goals";
import { getMyClubs, type PersonSummary } from "@/lib/data";
import { createClient } from "@/lib/supabase/server";

export interface ClubGoal extends ClubGoalRow {
  /** Leaders with their names and pictures, most first. */
  people: (PersonSummary & { amount: number })[];
}

/**
 * A club's goal for a year (by default the one its goal screen is about: this year, or next
 * year in December when this year has none). Null when you're not a member.
 */
export async function getClubGoal(clubId: string, year: number | null = null, withPeople = false): Promise<ClubGoal | null> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("club_goal", { p_club: clubId, p_year: year });
  const raw = ((data ?? []) as ClubGoalRow[])[0];
  if (!raw) return null;
  const goal: ClubGoalRow = {
    ...raw,
    year: Number(raw.year),
    target: raw.target === null ? null : Number(raw.target),
    progress: Number(raw.progress),
    members: Number(raw.members),
    contributors: Number(raw.contributors),
    my_amount: raw.my_amount === null ? null : Number(raw.my_amount),
    leaders: (raw.leaders ?? []).map((l) => ({ user_id: l.user_id, amount: Number(l.amount) })),
  };
  if (!withPeople || goal.leaders.length === 0) return { ...goal, people: [] };
  const { data: profiles } = await supabase
    .from("profiles")
    .select("id, username, display_name, avatar_url")
    .in("id", goal.leaders.map((l) => l.user_id));
  const byId = new Map(((profiles ?? []) as PersonSummary[]).map((p) => [p.id, p]));
  return {
    ...goal,
    people: goal.leaders.flatMap((l) => {
      const p = byId.get(l.user_id);
      return p ? [{ ...p, amount: l.amount }] : [];
    }),
  };
}

/**
 * What a club's goal screen shows: the goal of the year asked for (when it has one), else the
 * one it is about now; and in December, next year's under this year's, for whoever can set it
 * or once it is set.
 */
export async function getClubGoalScreen(clubId: string, year: number | null): Promise<{ goal: ClubGoal; next: ClubGoal | null } | null> {
  const ahead = nextClubGoalYear();
  const [asked, now, next] = await Promise.all([
    year ? getClubGoal(clubId, year, true) : null,
    getClubGoal(clubId, null, true),
    ahead ? getClubGoal(clubId, ahead) : null,
  ]);
  const goal = asked?.target ? asked : now;
  if (!goal) return null;
  return { goal, next: next && next.year === goal.year + 1 && (next.target || next.can_edit) ? next : null };
}

/** Each of your clubs with its goal (null when it has none, or it couldn't be read), in your clubs' order. */
export async function getClubGoals(): Promise<ClubWithGoal[]> {
  const clubs = await getMyClubs();
  const goals = await Promise.all(clubs.map((c) => getClubGoal(c.id)));
  return clubs.map((club, i) => ({ id: club.id, name: club.name, goal: goals[i] }));
}
