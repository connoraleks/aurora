import { siteJob } from "@/lib/job-auth";
import { copyTestflightFeedback } from "@/lib/testflight-feedback";

// Woken daily by the database (pg_cron). Copies TestFlight screenshot and crash feedback into
// the operator inbox. Only for callers with the jobs' secret: see src/lib/job-auth.ts.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const run = siteJob(async () => {
  const report = await copyTestflightFeedback();
  // Counts only, never a tester's words.
  console.log("testflight feedback", JSON.stringify(report));
  return report;
});

export const POST = run;
export const GET = run;
