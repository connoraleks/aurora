import "server-only";

import { describeNotification, notifyPrefs, wants, type NotificationRow } from "@/domain/notifications";
import { createAdminClient } from "@/lib/supabase/admin";
import { apnsConfig, sendPushes, type PushMessage } from "./apns";
import { emailConfigured, sendEmail } from "./email";

interface Claimed {
  notification: NotificationRow & { user_id: string; group_key: string | null };
  email: string | null;
  settings: { notify?: unknown; time_zone?: string | null };
  filter_profanity: boolean;
  unread: number;
  devices: { token: string; environment: "sandbox" | "production" }[];
}

export interface DeliveryReport {
  configured: boolean;
  claimed: number;
  pushed: number;
  emailed: number;
  reminders?: number;
}

const siteUrl = () => (process.env.NEXT_PUBLIC_SITE_URL || "https://bookworms.live").replace(/\/$/, "");

/**
 * Send push and email for notifications nobody has delivered yet. Safe to call any number of
 * times at once: each notification is claimed by exactly one caller.
 * With `sweep`, also queues meeting reminders and clears out old notifications first.
 */
export async function deliverPending({ sweep = false } = {}): Promise<DeliveryReport> {
  const admin = createAdminClient();
  if (!admin) return { configured: false, claimed: 0, pushed: 0, emailed: 0 };

  const report: DeliveryReport = { configured: true, claimed: 0, pushed: 0, emailed: 0 };
  if (sweep) {
    const { data } = await admin.rpc("queue_meeting_reminders");
    report.reminders = typeof data === "number" ? data : 0;
    await admin.rpc("prune_notifications");
  }

  const apns = apnsConfig();
  const canEmail = emailConfigured();
  const site = siteUrl();

  for (let batch = 0; batch < 5; batch++) {
    const { data, error } = await admin.rpc("claim_notification_deliveries", { p_limit: 200 });
    if (error) {
      console.error("claim_notification_deliveries failed", error.message);
      break;
    }
    const rows = (data ?? []) as Claimed[];
    if (rows.length === 0) break;
    report.claimed += rows.length;

    const pushes: PushMessage[] = [];
    const emails: Promise<boolean>[] = [];
    for (const row of rows) {
      const n = row.notification;
      const prefs = notifyPrefs(row.settings?.notify);
      // The batch is already marked delivered: one row that can't be described must not
      // stop everyone else's pushes and emails.
      let text: ReturnType<typeof describeNotification>;
      try {
        text = describeNotification(n, { timeZone: row.settings?.time_zone, filterProfanity: row.filter_profanity });
      } catch (error) {
        console.error("couldn't describe notification", n.id, error);
        continue;
      }
      if (apns && wants(prefs, n.kind, "push")) {
        for (const device of row.devices) {
          pushes.push({
            token: device.token,
            environment: device.environment,
            title: text.title,
            body: text.body,
            badge: row.unread,
            threadId: n.group_key ?? n.club_id ?? n.kind,
            data: { href: text.href, notification_id: n.id },
          });
        }
      }
      if (canEmail && row.email && wants(prefs, n.kind, "email")) {
        emails.push(
          sendEmail({ to: row.email, title: text.title, body: text.body, url: `${site}${text.href}`, settingsUrl: `${site}/settings#notifications` }),
        );
      }
    }

    const [pushResults, emailResults] = await Promise.all([
      apns ? sendPushes(apns, pushes) : Promise.resolve(new Map()),
      Promise.all(emails),
    ]);
    report.emailed += emailResults.filter(Boolean).length;
    const gone: string[] = [];
    for (const [token, result] of pushResults) {
      if (result === "sent") report.pushed++;
      if (result === "gone") gone.push(token);
    }
    // In small batches: the tokens go in the request URL.
    for (let i = 0; i < gone.length; i += 50) {
      const { error: pruneError } = await admin.from("push_devices").delete().in("token", gone.slice(i, i + 50));
      if (pruneError) console.warn("couldn't remove expired push devices", pruneError.message);
    }
    if (rows.length < 200) break;
  }
  return report;
}
