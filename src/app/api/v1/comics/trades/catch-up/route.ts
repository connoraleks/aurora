import { siteJob } from "@/lib/job-auth";
import { catchUpTradeLinks } from "@/lib/trade-links";

// Woken once an hour by the database (pg_cron). It links trades on people's shelves to the
// single issues they collect, a bounded number per call. Only for callers with the jobs'
// secret: see src/lib/job-auth.ts.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const run = siteJob(() => catchUpTradeLinks());

export const POST = run;
// For Vercel Cron (it only sends GET), on a host without pg_cron. Needs CRON_SECRET.
export const GET = run;
