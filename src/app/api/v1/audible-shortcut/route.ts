import { NextResponse } from "next/server";
import { audibleShortcutLink } from "@/domain/audible-shortcut";

/**
 * GET /api/v1/audible-shortcut — the ready-made "Log Audible" shortcut's iCloud link, or null.
 * The app's Settings → Log Audible automatically shows "Add the Log Audible shortcut" when
 * there is one. Public and the same for everyone.
 */
export function GET() {
  return NextResponse.json(
    { url: audibleShortcutLink() },
    { headers: { "Cache-Control": "public, max-age=0, s-maxage=300" } },
  );
}
