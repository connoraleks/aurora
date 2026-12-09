import "server-only";

import { cache } from "react";
import { createClient, getViewer } from "@/lib/supabase/server";

// Hand-written row shapes for what the UI reads today. Once a Supabase project exists,
// replace with generated types: `npm run db:types`.
export type ClubRole = "owner" | "admin" | "member";

export interface Profile {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
  bio: string | null;
  filter_profanity: boolean;
  onboarded_at: string | null;
}

export interface ClubSummary {
  id: string;
  name: string;
  description: string | null;
  role: ClubRole;
  member_count: number;
}

export const getMyProfile = cache(async (): Promise<Profile | null> => {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("profiles")
    .select("id, username, display_name, avatar_url, bio, filter_profanity, onboarded_at")
    .eq("id", viewer.id)
    .maybeSingle();
  // Surface real failures instead of treating them as "no profile": the app layout sends a
  // missing profile to /sign-in, which the proxy bounces straight back to /home.
  if (error) throw error;
  return data as Profile | null;
});

export async function getMyClubs(): Promise<ClubSummary[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("club_memberships")
    .select("role, clubs!inner(id, name, description, club_memberships(count))")
    .eq("user_id", viewer.id)
    .order("joined_at", { ascending: true });
  if (error) throw error;
  return (data ?? []).map((row) => {
    const club = row.clubs as unknown as {
      id: string;
      name: string;
      description: string | null;
      club_memberships: { count: number }[];
    };
    return {
      id: club.id,
      name: club.name,
      description: club.description,
      role: row.role as ClubRole,
      member_count: club.club_memberships[0]?.count ?? 0,
    };
  });
}

export interface ClubDetail {
  id: string;
  name: string;
  description: string | null;
  myRole: ClubRole;
  members: { user_id: string; role: ClubRole; joined_at: string; profile: Pick<Profile, "username" | "display_name" | "avatar_url"> | null }[];
  invites: { id: string; code: string; role: ClubRole; expires_at: string; max_uses: number | null; use_count: number }[];
  meetings: { id: string; title: string; starts_at: string; timezone: string; location: string | null }[];
  currentBooks: { id: string; status: string; book: { title: string; authors: string[]; cover_url: string | null } }[];
}

export async function getClub(clubId: string): Promise<ClubDetail | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();

  const { data: club } = await supabase.from("clubs").select("id, name, description").eq("id", clubId).maybeSingle();
  if (!club) return null;

  const [members, invites, meetings, books] = await Promise.all([
    supabase
      .from("club_memberships")
      .select("user_id, role, joined_at, profile:profiles(username, display_name, avatar_url)")
      .eq("club_id", clubId)
      .order("joined_at"),
    supabase
      .from("club_invites")
      .select("id, code, role, expires_at, max_uses, use_count")
      .eq("club_id", clubId)
      .is("revoked_at", null)
      .gt("expires_at", new Date().toISOString())
      .order("created_at", { ascending: false }),
    supabase
      .from("meetings")
      .select("id, title, starts_at, timezone, location")
      .eq("club_id", clubId)
      .gte("starts_at", new Date(Date.now() - 6 * 3600_000).toISOString())
      .order("starts_at")
      .limit(3),
    supabase
      .from("club_books")
      .select("id, status, book:books(title, authors, cover_url)")
      .eq("club_id", clubId)
      .in("status", ["current", "upcoming"])
      .order("created_at", { ascending: false }),
  ]);

  const memberRows = (members.data ?? []) as unknown as ClubDetail["members"];
  const myRole = memberRows.find((m) => m.user_id === viewer.id)?.role;
  if (!myRole) return null;

  return {
    ...club,
    myRole,
    members: memberRows,
    // RLS returns invites only to admins; members get an empty list.
    invites: (invites.data ?? []) as ClubDetail["invites"],
    meetings: (meetings.data ?? []) as ClubDetail["meetings"],
    currentBooks: (books.data ?? []) as unknown as ClubDetail["currentBooks"],
  };
}
