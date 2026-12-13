import { NextResponse } from "next/server";
import { deliverPending } from "@/lib/notify/deliver";

// Woken by the database (pg_net) right after notifications are written, and once a day by
// Vercel Cron (vercel.json) as a sweep that also queues meeting reminders. Calling it only
// sends what's already waiting, so it needs no secret.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

export async function POST() {
  const report = await deliverPending();
  return NextResponse.json(report, { status: report.configured ? 200 : 503 });
}

export async function GET() {
  const report = await deliverPending({ sweep: true });
  return NextResponse.json(report, { status: report.configured ? 200 : 503 });
}
