import { NextResponse } from "next/server";
import { z } from "zod";
import { confirmMatch, swapToOriginal } from "@/lib/imports";
import { authenticateRequest } from "@/lib/supabase/request";

/** POST /api/v1/imports/checks/:entryId — {action: "confirm"} keeps the match, "original" swaps to the export's details. */
export async function POST(request: Request, ctx: RouteContext<"/api/v1/imports/checks/[entryId]">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "Sign in again." }, { status: 401 });
  const id = z.uuid().safeParse((await ctx.params).entryId);
  const body = z.object({ action: z.enum(["confirm", "original"]) }).safeParse(await request.json().catch(() => null));
  if (!id.success || !body.success) return NextResponse.json({ error: "Bad request." }, { status: 400 });
  if (body.data.action === "confirm") await confirmMatch(auth.supabase, id.data);
  else if (!(await swapToOriginal(auth.supabase, id.data))) return NextResponse.json({ error: "Couldn't change that book." }, { status: 400 });
  return NextResponse.json({ ok: true });
}
