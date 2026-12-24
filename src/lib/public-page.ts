import "server-only";
import { cache } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";
import { parsePublicPage, type PublicPage } from "@/domain/public-page";
import { createClient } from "@/lib/supabase/server";

/**
 * A reader's public page, for anyone, signed in or not. Null when it's closed, when nobody has
 * that name, across a block, and before the migration is live: callers can't tell which.
 */
export const getPublicPage = cache(async (username: string): Promise<PublicPage | null> => {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("public_page", { p_username: username });
  return error ? null : parsePublicPage(data);
});

/**
 * Whether the reader switched their public page on. Its own small read, like the finish moment:
 * null before the migration is live or on any error, and then the switch is left out.
 */
export async function loadPublicPageChoice(supabase: SupabaseClient, userId: string): Promise<boolean | null> {
  try {
    const { data, error } = await supabase.from("user_settings").select("public_page").eq("user_id", userId).maybeSingle();
    if (error) return null;
    return (data as { public_page?: unknown } | null)?.public_page === true;
  } catch {
    return null;
  }
}
