/**
 * Parsing Audible catalog search results and Audnexus chapter lists (public metadata, no
 * Amazon login). Kept pure so it can be tested without the network.
 */
import { z } from "zod";

export interface AudibleCandidate {
  asin: string;
  title: string;
  authors: string[];
  narrators: string[];
  runtimeSeconds: number | null;
}

export interface AudibleChapters {
  asin: string;
  runtimeSeconds: number;
  chapters: { title: string; start: number }[];
}

export const ASIN = /^[0-9A-Z]{10}$/;

/** An ASIN from what someone pasted: the ASIN itself or an Audible/Amazon link. */
export function asinFromInput(input: string): string | null {
  const text = input.trim();
  if (ASIN.test(text.toUpperCase()) && /\d/.test(text)) return text.toUpperCase();
  const m = /(?:\/|^)(B0[0-9A-Z]{8}|\d{9}[\dX])(?:[/?#]|$)/i.exec(text);
  return m ? m[1].toUpperCase() : null;
}

const named = z.array(z.object({ name: z.string() }).loose()).nullish();
const catalog = z.object({
  products: z
    .array(
      z
        .object({
          asin: z.string(),
          title: z.string().nullish(),
          authors: named,
          narrators: named,
          runtime_length_min: z.number().nullish(),
        })
        .loose(),
    )
    .default([]),
});

export function parseAudibleCatalog(json: unknown): AudibleCandidate[] {
  const parsed = catalog.safeParse(json);
  if (!parsed.success) return [];
  return parsed.data.products
    .filter((p) => ASIN.test(p.asin) && p.title)
    .map((p) => ({
      asin: p.asin,
      title: p.title!.slice(0, 300),
      authors: (p.authors ?? []).map((a) => a.name).slice(0, 5),
      narrators: (p.narrators ?? []).map((a) => a.name).slice(0, 5),
      runtimeSeconds: p.runtime_length_min ? p.runtime_length_min * 60 : null,
    }));
}

const audnexus = z.object({
  asin: z.string(),
  runtimeLengthSec: z.number().positive(),
  chapters: z.array(z.object({ title: z.string(), startOffsetSec: z.number().nonnegative() }).loose()).min(1).max(1000),
});

export function parseAudnexusChapters(json: unknown): AudibleChapters | null {
  const parsed = audnexus.safeParse(json);
  if (!parsed.success) return null;
  const { asin, runtimeLengthSec, chapters } = parsed.data;
  const sorted = [...chapters].sort((a, b) => a.startOffsetSec - b.startOffsetSec);
  return {
    asin,
    runtimeSeconds: Math.round(runtimeLengthSec),
    chapters: sorted
      .filter((c) => c.startOffsetSec <= runtimeLengthSec)
      .map((c, i) => ({ title: c.title.trim().slice(0, 200) || `Chapter ${i + 1}`, start: Math.round(c.startOffsetSec) })),
  };
}
