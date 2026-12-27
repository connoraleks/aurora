import { catchUpAudioChapters } from "@/lib/audio-chapters";
import { siteJob } from "@/lib/job-auth";

// Woken every 20 minutes by the database (pg_cron). It looks up audiobook chapter times for
// books on people's shelves, a bounded number per call. Only for callers with the jobs'
// secret: see src/lib/job-auth.ts.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const run = siteJob(() => catchUpAudioChapters());

export const POST = run;
// For Vercel Cron (it only sends GET), on a host without pg_cron. Needs CRON_SECRET.
export const GET = run;
