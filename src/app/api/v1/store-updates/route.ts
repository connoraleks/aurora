import { NextResponse } from "next/server";
import { isSiteJob, notAJob } from "@/lib/job-auth";
import { runStoreUpdates, type StoreUpdatesMode } from "@/lib/store-updates";

// Woken every 10 minutes by the database (pg_cron). Posts new App Store versions and TestFlight
// builds to the club's Discord channel. Only for callers with the jobs' secret: see
// src/lib/job-auth.ts. A body of {"mode":"dry-run"} reports what it would post without posting;
// {"mode":"test"} sends a test post.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const MODES: StoreUpdatesMode[] = ["check", "dry-run", "test"];

async function run(request: Request) {
  if (!(await isSiteJob(request))) return notAJob();
  const body = request.method === "POST" ? ((await request.json().catch(() => ({}))) as { mode?: unknown }) : {};
  const mode = MODES.find((m) => m === body.mode) ?? "check";
  const report = await runStoreUpdates(mode);
  // The report carries version numbers and counts only, never the webhook or any notes.
  console.log("store updates", JSON.stringify(report));
  return NextResponse.json(report, { status: report.configured ? 200 : 503 });
}

export const POST = run;
export const GET = run;
