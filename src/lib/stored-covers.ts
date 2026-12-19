import "server-only";

import { NextResponse } from "next/server";
import {
  looksLikeJpeg,
  openLibraryCoverUrl,
  storedCoverObject,
  type CoverSize,
} from "@/domain/stored-covers";
import { publicEnv } from "@/lib/env";
import { catalogUserAgent } from "@/lib/open-library";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Serves /covers/ol/<id>-<size>.jpg from our own copy (see src/domain/stored-covers.ts).
 *
 * 1. Our copy in the public `catalog-covers` bucket, when there is one.
 * 2. Otherwise, for a cover some book, shelf copy or club uses: download it from Open Library
 *    once, keep it in the bucket, and serve it.
 * 3. Anything else (a search result nobody has added yet), or Open Library not answering:
 *    send the browser to Open Library, as before, and try again later.
 *
 * A served copy never changes (a new cover gets a new id), so it's cached for a year by the
 * CDN and by browsers and phones, and this code runs about once per cover per CDN region.
 */

const BUCKET = "catalog-covers";
const MAX_BYTES = 5 * 1024 * 1024;
const TIMEOUT_MS = 8000;

const KEEP = "public, max-age=31536000, s-maxage=31536000, immutable";
/** Not copied this time: let the CDN ask again in a while. */
const RETRY_SOON = "public, max-age=300, s-maxage=300";
const NOT_OURS = "public, max-age=3600, s-maxage=3600";

function served(bytes: Uint8Array, from: "copy" | "copied") {
  return new Response(bytes as BodyInit, {
    headers: {
      "Content-Type": "image/jpeg",
      "Content-Length": String(bytes.byteLength),
      "Cache-Control": KEEP,
      "X-Cover-Source": from,
    },
  });
}

function toOpenLibrary(id: number, size: CoverSize, cacheControl: string) {
  const res = NextResponse.redirect(openLibraryCoverUrl(id, size), 302);
  res.headers.set("Cache-Control", cacheControl);
  return res;
}

async function download(url: string, init?: RequestInit): Promise<Uint8Array | null> {
  try {
    const res = await fetch(url, { ...init, signal: AbortSignal.timeout(TIMEOUT_MS), cache: "no-store" });
    if (!res.ok) return null;
    const length = Number(res.headers.get("content-length") ?? 0);
    if (length > MAX_BYTES) return null;
    const bytes = new Uint8Array(await res.arrayBuffer());
    return bytes.byteLength <= MAX_BYTES && looksLikeJpeg(bytes) ? bytes : null;
  } catch {
    return null;
  }
}

export async function serveCatalogCover(id: number, size: CoverSize): Promise<Response> {
  const object = storedCoverObject(id, size);
  const publicUrl = `${publicEnv().NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/${BUCKET}/${object}`;

  const copy = await download(publicUrl);
  if (copy) return served(copy, "copy");

  const admin = createAdminClient();
  if (!admin) return toOpenLibrary(id, size, RETRY_SOON);

  const { data: known, error } = await admin.rpc("is_catalog_cover", { p_cover_id: id });
  if (error) return toOpenLibrary(id, size, RETRY_SOON);
  if (!known) return toOpenLibrary(id, size, NOT_OURS);

  // default=false: a 404 for a missing cover rather than a placeholder picture.
  const original = await download(`${openLibraryCoverUrl(id, size)}?default=false`, {
    headers: { "User-Agent": catalogUserAgent() },
  });
  if (!original) return toOpenLibrary(id, size, RETRY_SOON);

  const { error: uploadError } = await admin.storage.from(BUCKET).upload(object, original, {
    contentType: "image/jpeg",
    cacheControl: "31536000",
    upsert: false,
  });
  // Another request copying the same cover at the same moment is fine: the copy is the same.
  if (uploadError && !/exists|duplicate/i.test(uploadError.message)) {
    console.warn("Cover copy failed", id, size, uploadError.message);
  }
  return served(original, "copied");
}
