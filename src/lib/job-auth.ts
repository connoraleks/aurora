import "server-only";

import { createHash, timingSafeEqual } from "node:crypto";
import { NextResponse } from "next/server";
import { createAdminClient } from "@/lib/supabase/admin";

const digest = (text: string) => createHash("sha256").update(text).digest();

/**
 * Background jobs (sending notifications, the genre catch-up) are URLs, so they check who is
 * calling. Two callers are let in, both with `Authorization: Bearer <secret>`:
 *  - the database, which wakes the jobs with a secret it made and keeps to itself
 *    (app.config 'job_secret'; the website asks the database whether a secret is the one);
 *  - Vercel Cron, when CRON_SECRET is set in Vercel (it sends that by itself).
 */
export async function isSiteJob(request: Request): Promise<boolean> {
  const token = /^Bearer (\S{16,200})$/.exec(request.headers.get("authorization") ?? "")?.[1];
  if (!token) return false;

  const cron = process.env.CRON_SECRET?.trim();
  if (cron && timingSafeEqual(digest(token), digest(cron))) return true;

  const admin = createAdminClient();
  if (!admin) return false;
  const { data, error } = await admin.rpc("is_job_secret", { p_secret: token });
  if (error) console.error("is_job_secret failed", error.message);
  return !error && data === true;
}

/**
 * A job's route: anyone else is turned away, and the caller gets the job's report (503 when the
 * server has no key to do it with). `dynamic` and `maxDuration` stay in the route file, where
 * Next reads them.
 */
export function siteJob(work: (request: Request) => Promise<{ configured: boolean }>) {
  return async (request: Request): Promise<NextResponse> => {
    if (!(await isSiteJob(request))) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
    const report = await work(request);
    return NextResponse.json(report, { status: report.configured ? 200 : 503 });
  };
}
