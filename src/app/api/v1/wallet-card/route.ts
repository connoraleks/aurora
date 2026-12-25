import { NextResponse } from "next/server";
import { walletTheme } from "@/domain/card-theme";
import { isValidTimeZone } from "@/domain/meetings";
import { dayKey } from "@/domain/stats";
import { WALLET_CARD, WALLET_SPINES } from "@/domain/wallet-card";
import { publicEnv } from "@/lib/env";
import { loadCardTheme, loadLibraryCard, loadStackCard } from "@/lib/share-cards";
import { authenticateRequest } from "@/lib/supabase/request";
import { makeWalletCard, walletPassConfigured } from "@/lib/wallet-pass";

/** HEAD /api/v1/wallet-card → 204 when cards can be made, 404 when the certificate isn't set up. */
export function HEAD() {
  return new Response(null, { status: walletPassConfigured() ? 204 : 404 });
}

/**
 * GET /api/v1/wallet-card?tz=America/New_York → application/vnd.apple.pkpass
 *
 * The signed-in reader's library card for Apple Wallet (src/domain/wallet-card.ts says what is
 * on it). Only ever their own, read under RLS; private books stay off the spines. Nothing is
 * stored: the card is a copy, and adding it again replaces it.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  if (!walletPassConfigured()) return NextResponse.json({ error: "not_configured", message: WALLET_CARD.failed }, { status: 404 });
  const timeZone = new URL(request.url).searchParams.get("tz") ?? "UTC";
  if (!isValidTimeZone(timeZone)) return NextResponse.json({ error: "invalid_time_zone" }, { status: 400 });
  try {
    const [card, stack, theme] = await Promise.all([
      loadLibraryCard(auth.supabase, auth.userId, timeZone),
      // The spines are an extra: a card without them is still a card.
      loadStackCard(auth.supabase, auth.userId, WALLET_SPINES).catch(() => null),
      loadCardTheme(auth.supabase, auth.userId),
    ]);
    if (!card) return NextResponse.json({ error: "failed", message: WALLET_CARD.failed }, { status: 500 });
    const pass = await makeWalletCard(card, stack, {
      serial: auth.userId,
      pageUrl: `${publicEnv().NEXT_PUBLIC_SITE_URL.replace(/\/$/, "")}/people/${card.username}`,
      madeOn: dayKey(new Date(), timeZone),
      colors: theme && walletTheme(theme),
    });
    return new Response(pass as BodyInit, {
      headers: {
        "Content-Type": "application/vnd.apple.pkpass",
        "Content-Disposition": 'attachment; filename="library-card.pkpass"',
        "Cache-Control": "private, no-store",
      },
    });
  } catch (error) {
    console.error("wallet card failed", error instanceof Error ? error.message : error);
    return NextResponse.json({ error: "failed", message: WALLET_CARD.failed }, { status: 500 });
  }
}
