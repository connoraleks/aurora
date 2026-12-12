import { NextResponse } from "next/server";
import { z } from "zod";
import { importFromHardcover } from "@/lib/hardcover";
import { authenticateRequest } from "@/lib/supabase/request";

/** POST /api/v1/imports/hardcover — {key}: bring in the Hardcover library. The key is used once, never stored. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ ok: false, error: "Sign in again." }, { status: 401 });
  const body = z.object({ key: z.string().max(4000) }).safeParse(await request.json().catch(() => null));
  if (!body.success) return NextResponse.json({ ok: false, error: "Paste the whole API key from Hardcover." }, { status: 400 });
  return NextResponse.json(await importFromHardcover(auth.supabase, body.data.key));
}
