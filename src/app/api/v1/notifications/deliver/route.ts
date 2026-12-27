import { siteJob } from "@/lib/job-auth";
import { deliverPending } from "@/lib/notify/deliver";

// Woken by the database right after notifications are written (pg_net), and once a day
// (pg_cron) with `sweep`, which also queues meeting reminders and clears out old
// notifications. Only for callers with the jobs' secret: see src/lib/job-auth.ts.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

export const POST = siteJob(async (request) => {
  const body: unknown = await request.json().catch(() => null);
  return deliverPending({ sweep: typeof body === "object" && body !== null && (body as { sweep?: unknown }).sweep === true });
});

// For Vercel Cron (it only sends GET), on a host without pg_cron. Needs CRON_SECRET.
export const GET = siteJob(() => deliverPending({ sweep: true }));
