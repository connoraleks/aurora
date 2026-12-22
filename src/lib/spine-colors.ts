import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { after } from "next/server";
import sharp from "sharp";
import { quoteCardCoverAllowed } from "@/domain/quote-card";
import { MAX_PALETTE_URL, parsePalette, spinePalette, type SpinePalette } from "@/domain/spines";
import { loadCover } from "@/lib/card-art";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Spine colors (src/domain/spines.ts) for the covers on a bookcase. Each cover is read once,
 * on the server, and its colors kept in cover_palettes for the website and the iPhone app.
 * Only covers already on someone's shelf are read (the addresses come from the database,
 * never from a request), and only from the catalog hosts loadCover allows.
 */

/** A cover that couldn't be read is tried again after this long. */
const RETRY_FAILED_MS = 30 * 24 * 60 * 60 * 1000;
/** Covers read per page view (or iPhone request); the rest get theirs on the next one. */
export const PALETTES_PER_VISIT = 24;
const READ_AT_ONCE = 4;
const CHUNK = 80;

export interface PaletteLookup {
  palettes: Record<string, SpinePalette>;
  /** Covers with no colors yet (or whose last read failed long enough ago). */
  missing: string[];
}

/** The addresses worth looking up: real https covers, once each. */
export function paletteUrls(urls: Iterable<string | null | undefined>): string[] {
  const out = new Set<string>();
  for (const url of urls) if (url && url.length <= MAX_PALETTE_URL && url.startsWith("https://")) out.add(url);
  return [...out];
}

/** The colors already worked out for these covers, and the ones still to do. */
export async function lookUpPalettes(supabase: SupabaseClient, urls: string[]): Promise<PaletteLookup> {
  const palettes: Record<string, SpinePalette> = {};
  const known = new Set<string>();
  const chunks: string[][] = [];
  for (let i = 0; i < urls.length; i += CHUNK) chunks.push(urls.slice(i, i + CHUNK));
  const results = await Promise.all(
    chunks.map((chunk) => supabase.from("cover_palettes").select("cover_url, base, accent, ink, failed, checked_at").in("cover_url", chunk)),
  );
  const now = Date.now();
  for (const { data } of results) {
    for (const row of (data ?? []) as { cover_url: string; failed: boolean; checked_at: string }[]) {
      const palette = parsePalette(row);
      if (palette) {
        palettes[row.cover_url] = palette;
        known.add(row.cover_url);
      } else if (row.failed && now - Date.parse(row.checked_at) < RETRY_FAILED_MS) known.add(row.cover_url);
    }
  }
  return { palettes, missing: urls.filter((u) => !known.has(u)) };
}

/** One cover's colors from its pixels, or null when it can't be read. */
export async function readCoverPalette(url: string): Promise<SpinePalette | null> {
  if (!quoteCardCoverAllowed(url, process.env.NEXT_PUBLIC_SUPABASE_URL)) return null;
  const dataUrl = await loadCover(url);
  if (!dataUrl) return null;
  try {
    const bytes = Buffer.from(dataUrl.slice(dataUrl.indexOf(",") + 1), "base64");
    const raw = await sharp(bytes, { limitInputPixels: 40_000_000 }).removeAlpha().resize(48, 72, { fit: "fill" }).raw().toBuffer();
    return spinePalette(raw);
  } catch {
    return null;
  }
}

/**
 * Works out and keeps the colors of up to `limit` covers, a few at a time. Returns the ones it
 * found. Needs the server key (cover_palettes is written by the server only); without it,
 * nothing is kept and the spines keep their stand-in colors.
 */
export async function fillPalettes(urls: string[], limit = PALETTES_PER_VISIT): Promise<Record<string, SpinePalette>> {
  const admin = createAdminClient();
  if (!admin) return {};
  const todo = urls.slice(0, limit);
  const found: Record<string, SpinePalette> = {};
  for (let i = 0; i < todo.length; i += READ_AT_ONCE) {
    const batch = todo.slice(i, i + READ_AT_ONCE);
    const read = await Promise.all(batch.map(async (url) => [url, await readCoverPalette(url)] as const));
    const rows = read.map(([url, p]) =>
      p ? { cover_url: url, ...p, failed: false, checked_at: new Date().toISOString() } : { cover_url: url, base: null, accent: null, ink: null, failed: true, checked_at: new Date().toISOString() },
    );
    const { error } = await admin.from("cover_palettes").upsert(rows, { onConflict: "cover_url" });
    if (error) console.warn("Spine colors not kept", error.message);
    for (const [url, p] of read) if (p) found[url] = p;
  }
  return found;
}

/**
 * The spine colors a bookcase page needs: the ones already kept, now; the missing ones are
 * worked out after the page is sent, so they're there on the next visit.
 */
export async function bookcasePalettes(supabase: SupabaseClient, coverUrls: Iterable<string | null | undefined>): Promise<Record<string, SpinePalette>> {
  const { palettes, missing } = await lookUpPalettes(supabase, paletteUrls(coverUrls));
  if (missing.length) after(() => fillPalettes(missing).then(() => undefined, () => undefined));
  return palettes;
}
