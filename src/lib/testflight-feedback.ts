import "server-only";

import { APP_STORE_ID } from "@/domain/app-store-updates.mjs";
import { ascClient, type AscItem } from "@/lib/app-store-connect";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Copies TestFlight feedback (screenshots with a comment, and crash reports with a comment)
 * from App Store Connect into public.feedback (source 'testflight'), so it shows in the
 * operator inbox at bookworms.live/reports with everything else readers tell us.
 *
 * Woken daily by the database (pg_cron → /api/v1/testflight-feedback). Uses the App Store
 * Connect key the Discord posts use (app.config, see docs/app-store-updates.md). Reports
 * counts only: never a tester's words or email.
 */

export interface FeedbackCopyReport {
  configured: boolean;
  screenshots: number;
  crashes: number;
  added: number;
  problems: string[];
}

const pick = (a: Record<string, unknown>, ...keys: string[]) =>
  keys.map((k) => a[k]).find((v): v is string => typeof v === "string" && v.trim() !== "") ?? null;

export function toFeedbackRow(item: AscItem, kind: "screenshot" | "crash") {
  const a = item.attributes ?? {};
  const comment = pick(a, "comment") ?? (kind === "crash" ? "(crash report, no comment)" : "(screenshot, no comment)");
  const shots = Array.isArray(a.screenshots)
    ? (a.screenshots as { url?: unknown }[]).map((s) => s?.url).filter((u): u is string => typeof u === "string" && u !== "")
    : [];
  const body = [kind === "crash" ? `Crash: ${comment}` : comment, ...shots.map((u, i) => `Screenshot ${i + 1}: ${u}`)]
    .join("\n")
    .slice(0, 2000);
  const os = pick(a, "osVersion");
  const device = [pick(a, "deviceModel"), os && `iOS ${os}`].filter(Boolean).join(", ") || null;
  return {
    body,
    platform: "ios",
    source: "testflight",
    external_id: `${kind}:${item.id}`,
    screen: "TestFlight",
    app_version: pick(a, "appVersion", "buildVersion", "bundleVersion")?.slice(0, 40) ?? null,
    device: device?.slice(0, 120) ?? null,
    created_at: pick(a, "createdDate", "timestamp") ?? new Date().toISOString(),
  };
}

export async function copyTestflightFeedback(): Promise<FeedbackCopyReport> {
  const report: FeedbackCopyReport = { configured: false, screenshots: 0, crashes: 0, added: 0, problems: [] };
  const admin = createAdminClient();
  if (!admin) return report;

  const { data, error } = await admin.rpc("app_store_connect_key");
  if (error) {
    report.problems.push(`key: ${error.message}`);
    return report;
  }
  const key = data as { keyId: string | null; issuerId: string | null; privateKey: string | null };
  if (!key?.keyId || !key.issuerId || !key.privateKey) return report;
  report.configured = true;

  const asc = ascClient({ keyId: key.keyId, issuerId: key.issuerId, privateKey: key.privateKey });
  let shots: AscItem[];
  let crashes: AscItem[];
  try {
    [shots, crashes] = await Promise.all([
      asc.all(`/v1/apps/${APP_STORE_ID}/betaFeedbackScreenshotSubmissions?limit=200`),
      asc.all(`/v1/apps/${APP_STORE_ID}/betaFeedbackCrashSubmissions?limit=200`),
    ]);
  } catch (e) {
    report.problems.push((e as Error).message);
    return report;
  }
  report.screenshots = shots.length;
  report.crashes = crashes.length;

  const rows = [...shots.map((s) => toFeedbackRow(s, "screenshot")), ...crashes.map((c) => toFeedbackRow(c, "crash"))];
  if (rows.length === 0) return report;

  // Ones already copied are left alone, so handled notes stay handled.
  const saved = await admin
    .from("feedback")
    .upsert(rows, { onConflict: "external_id", ignoreDuplicates: true })
    .select("id");
  if (saved.error) report.problems.push(`save: ${saved.error.message}`);
  else report.added = saved.data?.length ?? 0;
  return report;
}
