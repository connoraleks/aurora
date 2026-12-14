import { NextResponse } from "next/server";
import { catchUpGenres } from "@/lib/genre-catch-up";

// Woken once an hour by Vercel Cron (vercel.json). It only fills in genres that books on
// people's shelves are missing, a bounded number per call, and repeated calls ask the
// catalog nothing new (answers are cached), so like the notification sweep it needs no
// secret. When CRON_SECRET is set in Vercel, Vercel sends it and anyone else is turned away.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

export async function GET(request: Request) {
  const secret = process.env.CRON_SECRET?.trim();
  if (secret && request.headers.get("authorization") !== `Bearer ${secret}`) {
    return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  }
  const report = await catchUpGenres();
  return NextResponse.json(report, { status: report.configured ? 200 : 503 });
}
