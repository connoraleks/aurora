import { NextResponse } from "next/server";
import { z } from "zod";
import { authenticateRequest } from "@/lib/supabase/request";

/** POST /api/v1/imports/:id/undo — remove what the import added (books logged since stay). */
export async function POST(request: Request, ctx: RouteContext<"/api/v1/imports/[importId]/undo">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "Sign in again." }, { status: 401 });
  const id = z.uuid().safeParse((await ctx.params).importId);
  if (!id.success) return NextResponse.json({ error: "Not found." }, { status: 404 });
  const { error } = await auth.supabase.rpc("undo_import", { p_import: id.data });
  if (error) return NextResponse.json({ error: "Couldn't do that. Try again." }, { status: 400 });
  return NextResponse.json({ ok: true });
}
