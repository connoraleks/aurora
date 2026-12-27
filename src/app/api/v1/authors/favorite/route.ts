import { NextResponse } from "next/server";
import { z } from "zod";
import { setFavoriteAuthor } from "@/lib/authors";
import { authenticateRequest } from "@/lib/supabase/request";

const schema = z.object({ name: z.string().trim().min(2).max(200), favorite: z.boolean() });

/**
 * POST /api/v1/authors/favorite {name, favorite} — the heart on an author's page: puts them on
 * the favorites of your profile, or takes them off. Answers {favorite}, or 409 {error} with a
 * reason to show (five favorites already).
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "Sign in again." }, { status: 401 });
  const body = schema.safeParse(await request.json().catch(() => null));
  if (!body.success) return NextResponse.json({ error: "Bad request." }, { status: 400 });
  const result = await setFavoriteAuthor(auth.supabase, auth.userId, body.data.name, body.data.favorite);
  return NextResponse.json(result, { status: "error" in result ? 409 : 200 });
}
