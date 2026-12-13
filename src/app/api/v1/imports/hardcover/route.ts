import { NextResponse } from "next/server";

/**
 * POST /api/v1/imports/hardcover — gone. Hardcover libraries come in from Hardcover's CSV
 * export now (/api/v1/imports/parse), so nobody pastes an API key. Older app builds still
 * call this; they get a sentence to show.
 */
export async function POST() {
  return NextResponse.json(
    { ok: false, error: "Hardcover imports now use Hardcover's export file. Update Book Worms, or import the file on bookworms.live." },
    { status: 410 },
  );
}
