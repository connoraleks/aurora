import { NextResponse } from "next/server";
import { readExportFile } from "@/domain/export-file";
import { ImportFileError, NOT_AN_EXPORT, SOURCE_LABEL, summarize } from "@/domain/imports";
import { authenticateRequest } from "@/lib/supabase/request";

/** Requests over this are refused before the host's own limit (about 4.5 MB) would. */
const MAX_BYTES = 4_000_000;

/**
 * POST /api/v1/imports/parse — the iPhone app sends an export file (a CSV, or Amazon's Audible
 * zip, as the raw body) and gets back its source, rows and a summary, so the app shares the
 * website's parser. Nothing is stored.
 *
 * `?sources=all` says the app starts the import with the source it's told here. Builds from
 * before that always start a Goodreads import, so they only get Goodreads files read.
 * `?audible=1` says the app knows Audible files; older builds are told to update for them.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "Sign in again." }, { status: 401 });
  const bytes = new Uint8Array(await request.arrayBuffer());
  if (bytes.length > MAX_BYTES) {
    return NextResponse.json({ error: "That file is too big to import from the phone. Import it on bookworms.live instead." }, { status: 413 });
  }
  const params = new URL(request.url).searchParams;
  try {
    const parsed = await readExportFile(bytes, params.get("name") ?? "");
    const known = parsed.source === "goodreads" || (params.get("sources") === "all" && (parsed.source !== "audible" || params.get("audible") === "1"));
    if (!known) {
      const message = `That's a ${SOURCE_LABEL[parsed.source]} export. Update Book Worms to import it here, or import it on bookworms.live.`;
      return NextResponse.json({ error: message }, { status: 422 });
    }
    if (parsed.rows.length === 0) return NextResponse.json({ error: "That export has no books in it." }, { status: 422 });
    return NextResponse.json({ source: parsed.source, rows: parsed.rows, skipped: parsed.skipped, summary: summarize(parsed.rows) });
  } catch (error) {
    const message = error instanceof ImportFileError ? error.message : NOT_AN_EXPORT;
    return NextResponse.json({ error: message }, { status: 422 });
  }
}
