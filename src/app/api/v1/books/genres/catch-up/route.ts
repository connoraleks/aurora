import { NextResponse } from "next/server";
import { catchUpGenres } from "@/lib/genre-catch-up";
import { isSiteJob, notAJob } from "@/lib/job-auth";

// Woken once an hour by the database (pg_cron). It fills in genres that books on people's
// shelves are missing, a bounded number per call. Only for callers with the jobs' secret:
// see src/lib/job-auth.ts.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

async function run(request: Request) {
  if (!(await isSiteJob(request))) return notAJob();
  const report = await catchUpGenres();
  return NextResponse.json(report, { status: report.configured ? 200 : 503 });
}

export const POST = run;
// For Vercel Cron (it only sends GET), on a host without pg_cron. Needs CRON_SECRET.
export const GET = run;
