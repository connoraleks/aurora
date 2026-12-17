import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DEFAULT_FINISH_MOMENT, parseFinishMoment, type FinishMoment } from "@/domain/finish-moment";
import { createClient, getViewer } from "@/lib/supabase/server";

/**
 * What the reader chose to happen when they finish a book (Settings → Appearance). Its own
 * small read: before the finish moment migration is live, on any error, or for a reader who
 * never saved a setting, it is the stamp, so a page never fails over it.
 */
export async function loadFinishMoment(supabase: SupabaseClient, userId: string): Promise<FinishMoment> {
  try {
    const { data, error } = await supabase.from("user_settings").select("finish_moment").eq("user_id", userId).maybeSingle();
    if (error || !data) return DEFAULT_FINISH_MOMENT;
    return parseFinishMoment((data as { finish_moment?: unknown }).finish_moment);
  } catch {
    return DEFAULT_FINISH_MOMENT;
  }
}

/** The signed-in reader's choice (the stamp when signed out). */
export async function loadMyFinishMoment(): Promise<FinishMoment> {
  const viewer = await getViewer();
  if (!viewer) return DEFAULT_FINISH_MOMENT;
  return loadFinishMoment(await createClient(), viewer.id);
}
