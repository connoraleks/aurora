import { NextResponse } from "next/server";
import { z } from "zod";
import { revokeAppleAuthorization } from "@/lib/apple-revoke";
import { authenticateRequest } from "@/lib/supabase/request";

const Body = z.object({ authorization_code: z.string().min(10).max(2000) });

/**
 * POST /api/v1/me/apple-revoke — the iPhone app calls this right before deleting an account that
 * uses Sign in with Apple, with a fresh authorization code from Apple. Best effort: the app goes
 * on to delete the account whatever this returns.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  const parsed = Body.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return NextResponse.json({ error: "bad_request" }, { status: 400 });

  const result = await revokeAppleAuthorization(parsed.data.authorization_code);
  return NextResponse.json({ result }, { headers: { "Cache-Control": "no-store" } });
}
