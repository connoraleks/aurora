import { catchUpCovers } from "@/lib/covers";
import { siteJob } from "@/lib/job-auth";

// Woken every ten minutes by the database (pg_cron). It looks for covers of books that have none
// or one nobody checked, and of books that were suggested, a bounded number per call. Only for callers with the jobs' secret: see
// src/lib/job-auth.ts.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const run = siteJob(() => catchUpCovers());

export const POST = run;
// For Vercel Cron (it only sends GET), on a host without pg_cron. Needs CRON_SECRET.
export const GET = run;
