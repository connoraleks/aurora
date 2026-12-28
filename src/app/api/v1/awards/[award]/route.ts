import { NextResponse } from "next/server";
import { awardBySlug } from "@/domain/awards";
import { awardChoice, loadAward } from "@/lib/awards";
import { authenticateRequest } from "@/lib/supabase/request";

// Covers nobody picked yet are looked up after the answer is sent (src/lib/suggested-covers.ts).
export const maxDuration = 60;

/**
 * GET /api/v1/awards/:award[?category=fiction][&view=winners][&decade=2010]: one award's books.
 * { name, about, site, category, view, decade, categories: [{ slug, name }], decades, read, total,
 *   rows }, `rows` as in /api/v1/discover: one per year, or one per decade when view is "winners".
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/awards/[award]">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const award = awardBySlug((await ctx.params).award);
  const params = new URL(request.url).searchParams;
  const choice = award && awardChoice(award, { category: params.get("category"), view: params.get("view"), decade: params.get("decade") });
  if (!award || !choice) return NextResponse.json({ error: "not found" }, { status: 404 });
  const page = await loadAward(auth.supabase, auth.userId, award, choice);
  return NextResponse.json(
    { name: award.name, about: award.about, site: award.site, category: choice.category.slug, view: choice.view, decade: choice.decade, ...page },
    { headers: { "Cache-Control": "private, no-store" } },
  );
}
