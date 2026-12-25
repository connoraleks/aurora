import { cookies } from "next/headers";
import { cache } from "react";
import { MAKE_IT_YOURS_COOKIE, makeItYoursState, type MakeItYoursState } from "@/domain/make-it-yours";
import { createClient, getViewer } from "@/lib/supabase/server";

/**
 * Whether you've had the Make it yours walkthrough. This browser usually knows (a cookie);
 * otherwise the account does, asked once per request however many parts of the page want to know.
 */
export const getMakeItYoursState = cache(async (): Promise<MakeItYoursState> => {
  const [viewer, cookieStore] = await Promise.all([getViewer(), cookies()]);
  if (!viewer) return "unknown";
  if (cookieStore.get(MAKE_IT_YOURS_COOKIE)?.value === viewer.id) return "seen";
  const supabase = await createClient();
  return makeItYoursState(
    await supabase
      .from("signup_answers")
      .select("make_it_yours_seen_at")
      .eq("user_id", viewer.id)
      .maybeSingle<{ make_it_yours_seen_at: string | null }>(),
  );
});
