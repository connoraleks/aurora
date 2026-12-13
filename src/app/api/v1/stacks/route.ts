import { NextResponse } from "next/server";
import { nameStacks } from "@/lib/stack-names";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * Your stacks' names by id, with automatic names worked out from their books (series, looked
 * up if missing, else author). The iPhone app asks here so both apps name stacks the same way.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const names = await nameStacks(auth.supabase, auth.userId);
  return NextResponse.json({ names }, { headers: { "cache-control": "no-store" } });
}
