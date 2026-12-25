import "server-only";

import { cache } from "react";
import type { NotificationRow } from "@/domain/notifications";
import { NOTIFICATION_COLUMNS } from "@/lib/reads";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface NotificationBadges {
  unread: number;
  friends: number;
  clubs: Record<string, number>;
  /** Conversations with something new in them. Not part of `unread`: messages stay out of the bell. */
  messages: number;
}

export const EMPTY_BADGES: NotificationBadges = { unread: 0, friends: 0, clubs: {}, messages: 0 };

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
    .select(NOTIFICATION_COLUMNS)
    .order("updated_at", { ascending: false })
    .limit(limit);
  if (error) throw error;
  return (data ?? []) as NotificationRow[];
});

/**
 * "N new" per club book on a club page: comments you haven't seen since your last visit to that
 * discussion (or unlocked by your reading since), the same count as the club card's.
 */
export async function getClubDiscussionUnread(clubId: string): Promise<Record<string, number>> {
  const viewer = await getViewer();
  if (!viewer) return {};
  const supabase = await createClient();
  const { data } = await supabase.rpc("club_discussion_new", { p_club: clubId });
  const counts: Record<string, number> = {};
  for (const row of (data ?? []) as { club_book_id: string; new_comments: number }[]) {
    if (row.new_comments > 0) counts[row.club_book_id] = row.new_comments;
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
