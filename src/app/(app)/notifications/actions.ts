"use server";

import { revalidatePath } from "next/cache";
import { isValidTimeZone } from "@/domain/meetings";
import { notifyPrefs, type NotifyPrefs } from "@/domain/notifications";
import { createClient, getViewer } from "@/lib/supabase/server";

/** Mark some notifications (or all, with no ids) read. Returns how many are still unread. */
export async function markNotificationsReadAction(ids?: string[]): Promise<number | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("mark_notifications_read", { p_ids: ids?.length ? ids : null });
  if (error) return null;
  revalidatePath("/", "layout");
  return data as number;
}

export async function saveNotifyPrefsAction(prefs: NotifyPrefs): Promise<{ error?: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const supabase = await createClient();
  const { error } = await supabase
    .from("user_settings")
    .upsert({ user_id: viewer.id, notify: notifyPrefs(prefs) }, { onConflict: "user_id" });
  return error ? { error: "Couldn't save that. Try again." } : {};
}

/** Remember the browser's time zone, so push and email give meeting times in it. */
export async function saveTimeZoneAction(zone: string): Promise<void> {
  const viewer = await getViewer();
  if (!viewer || !isValidTimeZone(zone) || zone.length > 64) return;
  const supabase = await createClient();
  await supabase.from("user_settings").upsert({ user_id: viewer.id, time_zone: zone }, { onConflict: "user_id" });
}
