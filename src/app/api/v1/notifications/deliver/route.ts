import { NextResponse } from "next/server";
import { isSiteJob, notAJob } from "@/lib/job-auth";
import { deliverPending } from "@/lib/notify/deliver";

// Woken by the database right after notifications are written (pg_net), and once a day
// (pg_cron) with `sweep`, which also queues meeting reminders and clears out old
// notifications. Only for callers with the jobs' secret: see src/lib/job-auth.ts.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

export async function POST(request: Request) {
  if (!(await isSiteJob(request))) return notAJob();
  const body: unknown = await request.json().catch(() => null);
  const sweep = typeof body === "object" && body !== null && (body as { sweep?: unknown }).sweep === true;
  const report = await deliverPending({ sweep });
  return NextResponse.json(report, { status: report.configured ? 200 : 503 });
}

// For Vercel Cron (it only sends GET), on a host without pg_cron. Needs CRON_SECRET.
export async function GET(request: Request) {
  if (!(await isSiteJob(request))) return notAJob();
  const report = await deliverPending({ sweep: true });
  return NextResponse.json(report, { status: report.configured ? 200 : 503 });
}
