"use server";

import { revalidatePath } from "next/cache";
import { createClient, getViewer } from "@/lib/supabase/server";

/** The walkthrough opened: it won't open by itself again, on any device. */
export async function markMakeItYoursSeenAction(): Promise<void> {
  const viewer = await getViewer();
  if (!viewer) return;
  const supabase = await createClient();
  await supabase
    .from("signup_answers")
    .upsert({ user_id: viewer.id, make_it_yours_seen_at: new Date().toISOString() }, { onConflict: "user_id" });
  // The browser may still remember that Home led here.
  revalidatePath("/home");
}
