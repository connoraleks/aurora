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

export interface AudibleProduct {
  asin: string;
  title: string;
  authors: string[];
  seriesName: string | null;
  seriesPosition: number | null;
  runtimeSeconds: number | null;
}

const product = z.object({
  product: z
    .object({
      asin: z.string(),
      title: z.string().nullish(),
      authors: named,
      series: z.array(z.object({ title: z.string().nullish(), sequence: z.string().nullish() }).loose()).nullish(),
      runtime_length_min: z.number().nullish(),
    })
    .loose(),
});

/** One title from Audible's public catalog (GET /1.0/catalog/products/{asin}). */
export function parseAudibleProduct(json: unknown): AudibleProduct | null {
  const parsed = product.safeParse(json);
  if (!parsed.success) return null;
  const p = parsed.data.product;
  if (!ASIN.test(p.asin) || !p.title) return null;
  const series = p.series?.find((s) => s.title);
  const position = Number.parseFloat(series?.sequence ?? "");
  return {
    asin: p.asin,
    title: p.title.slice(0, 500),
    authors: (p.authors ?? []).map((a) => a.name.trim().slice(0, 200)).filter(Boolean).slice(0, 10),
    seriesName: series?.title?.slice(0, 300) ?? null,
    seriesPosition: Number.isFinite(position) && position >= 0 && position < 10000 ? position : null,
    runtimeSeconds: p.runtime_length_min && p.runtime_length_min > 0 ? Math.round(p.runtime_length_min * 60) : null,
  };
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
