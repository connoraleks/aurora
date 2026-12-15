import "server-only";

import { cache } from "react";
import type { NotificationRow } from "@/domain/notifications";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface NotificationBadges {
  unread: number;
  friends: number;
  clubs: Record<string, number>;
}

export const EMPTY_BADGES: NotificationBadges = { unread: 0, friends: 0, clubs: {} };

/** Unread counts for the bell and nav badges. */
export const getNotificationBadges = cache(async (): Promise<NotificationBadges> => {
  const viewer = await getViewer();
  if (!viewer) return EMPTY_BADGES;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("notification_badges");
  if (error || !data) return EMPTY_BADGES;
  return { ...EMPTY_BADGES, ...(data as NotificationBadges) };
});

/** Your notification settings and saved time zone (user_settings.notify / time_zone). */
export const getNotifySettings = cache(async (): Promise<{ notify: unknown; time_zone: string | null }> => {
  const viewer = await getViewer();
  if (!viewer) return { notify: {}, time_zone: null };
  const supabase = await createClient();
  const { data } = await supabase.from("user_settings").select("notify, time_zone").eq("user_id", viewer.id).maybeSingle();
  return { notify: data?.notify ?? {}, time_zone: (data?.time_zone as string | null) ?? null };
});

/** Cached per request, so a page can start it early for a component further down (Home's New for you). */
export const getMyNotifications = cache(async (limit = 60): Promise<NotificationRow[]> => {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("notifications")
    .select("id, kind, club_id, subject_id, data, created_at, updated_at, read_at")
    .order("updated_at", { ascending: false })
    .limit(limit);
  if (error) throw error;
  return (data ?? []) as NotificationRow[];
});

/**
 * Unread comment and reply notifications in one club, counted per club book. These keep the
 * Clubs badge lit until that book's discussion is opened, so the club page shows where they are.
 */
export async function getClubDiscussionUnread(clubId: string): Promise<Record<string, number>> {
  const viewer = await getViewer();
  if (!viewer) return {};
  const supabase = await createClient();
  const { data } = await supabase
    .from("notifications")
    .select("club_book_id:data->>club_book_id, count:data->>count")
    .eq("user_id", viewer.id)
    .eq("club_id", clubId)
    .is("read_at", null)
    .in("kind", ["reply", "discussion"])
    .limit(500);
  const counts: Record<string, number> = {};
  // New comments on one book are grouped into one notification with a running count.
  for (const row of (data ?? []) as { club_book_id: string | null; count: string | null }[]) {
    if (row.club_book_id) counts[row.club_book_id] = (counts[row.club_book_id] ?? 0) + Math.max(1, Number(row.count) || 1);
  }
  return counts;
}

/** Mark notifications about a place read when someone opens it (best effort). */
export async function markSeen(where: { club?: string; clubBook?: string; friends?: boolean }) {
  const viewer = await getViewer();
  if (!viewer) return;
  const supabase = await createClient();
  await supabase.rpc("mark_notifications_read_for", {
    p_club: where.club ?? null,
    p_club_book: where.clubBook ?? null,
    p_friends: where.friends ?? false,
  });
}
