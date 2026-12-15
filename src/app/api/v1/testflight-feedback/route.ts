import { NextResponse } from "next/server";
import { isSiteJob, notAJob } from "@/lib/job-auth";
import { copyTestflightFeedback } from "@/lib/testflight-feedback";

// Woken daily by the database (pg_cron). Copies TestFlight screenshot and crash feedback into
// the operator inbox. Only for callers with the jobs' secret: see src/lib/job-auth.ts.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

async function run(request: Request) {
  if (!(await isSiteJob(request))) return notAJob();
  const report = await copyTestflightFeedback();
  // Counts only, never a tester's words.
  console.log("testflight feedback", JSON.stringify(report));
  return NextResponse.json(report, { status: report.configured ? 200 : 503 });
}

export const POST = run;
export const GET = run;
