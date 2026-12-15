"use server";

import { revalidatePath } from "next/cache";
import { clearMyCheers } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";

/** The ✕ by Home's cheers: puts them away on every device and marks cheer notifications read. */
export async function clearCheersAction(): Promise<boolean> {
  const viewer = await getViewer();
  if (!viewer) return false;
  const ok = await clearMyCheers();
  if (ok) revalidatePath("/", "layout");
  return ok;
}
