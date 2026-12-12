import { NextResponse } from "next/server";
import { ImportFileError, parseExport, summarize } from "@/domain/imports";
import { authenticateRequest } from "@/lib/supabase/request";

/** Requests over this are refused before the host's own limit (about 4.5 MB) would. */
const MAX_BYTES = 4_000_000;

/**
 * POST /api/v1/imports/parse — the iPhone app sends an export file (text/csv body) and gets
 * back its rows and a summary, so the app shares the website's parser. Nothing is stored.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "Sign in again." }, { status: 401 });
  const text = await request.text();
  if (text.length > MAX_BYTES) {
    return NextResponse.json({ error: "That file is too big to import from the phone. Import it on bookworms.live instead." }, { status: 413 });
  }
  try {
    const parsed = parseExport(text);
    if (parsed.rows.length === 0) return NextResponse.json({ error: "That export has no books in it." }, { status: 422 });
    return NextResponse.json({ source: parsed.source, rows: parsed.rows, skipped: parsed.skipped, summary: summarize(parsed.rows) });
  } catch (error) {
    const message = error instanceof ImportFileError ? error.message : "Couldn't read that file. Choose the .csv file Goodreads gave you.";
    return NextResponse.json({ error: message }, { status: 422 });
  }
}
