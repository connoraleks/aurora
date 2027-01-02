import "server-only";

import { describeNotification, isMessageKind, notifyPrefs, wants, type NotificationRow } from "@/domain/notifications";
import { createAdminClient } from "@/lib/supabase/admin";
import { apnsConfig, sendPushes, type PushMessage } from "./apns";
import { emailConfigured, sendEmail, type EmailResult } from "./email";
import { fcmConfig, scrambled, sendAndroid, type AndroidPush } from "./fcm";

interface Claimed {
  notification: NotificationRow & { user_id: string; group_key: string | null };
  email: string | null;
  settings: { notify?: unknown; time_zone?: string | null };
  filter_profanity: boolean;
  unread: number;
  devices: { token: string; environment: "sandbox" | "production"; platform?: "ios" | "android" }[];
  /** Null the first time. On a later try: what is still owed after a failed send. */
  retry?: { attempts: number; email: boolean; push: string[] } | null;
}

/** What one notification is still owed after a try: its email, and the phones that got no push. */
interface Owed {
  id: string;
  email: boolean;
  push: string[];
}

export interface DeliveryReport {
  configured: boolean;
  claimed: number;
  pushed: number;
  emailed: number;
  /** Notifications with a failed push or email that will be tried again. */
  retrying: number;
  reminders?: number;
}

const siteUrl = () => (process.env.NEXT_PUBLIC_SITE_URL || "https://bookworms.live").replace(/\/$/, "");

/**
 * Send push and email for notifications nobody has delivered yet. Safe to call any number of
 * times at once: each notification is claimed by exactly one caller.
 * A push or email that fails for a reason that may pass is handed back to the database, which
 * offers just that part again later (5 minutes, 30 minutes, 3 hours, then it gives up).
 * With `sweep`, also queues meeting reminders and clears out old notifications first.
 */
export async function deliverPending({ sweep = false } = {}): Promise<DeliveryReport> {
  const admin = createAdminClient();
  if (!admin) return { configured: false, claimed: 0, pushed: 0, emailed: 0, retrying: 0 };

  const report: DeliveryReport = { configured: true, claimed: 0, pushed: 0, emailed: 0, retrying: 0 };
  if (sweep) {
    const { data } = await admin.rpc("queue_meeting_reminders");
    report.reminders = typeof data === "number" ? data : 0;
    await admin.rpc("prune_notifications");
  }

  const apns = apnsConfig();
  const fcm = fcmConfig();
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

    // Each with the notification it belongs to.
    const iphones: { id: string; push: PushMessage }[] = [];
    const androids: { id: string; push: AndroidPush }[] = [];
    const emails: { id: string; sent: Promise<EmailResult> }[] = [];
    for (const row of rows) {
      const n = row.notification;
      const retry = row.retry ?? null;
      // They've seen it in the app since the first try: a late push or email is only noise.
      if (retry && n.read_at) continue;
      // A message read as it came in, on a phone or page with the chat open, needs no push at all.
      if (isMessageKind(n.kind) && n.read_at) continue;
      const prefs = notifyPrefs(row.settings?.notify);
      // The batch is already claimed: one row that can't be described must not stop
      // everyone else's pushes and emails.
      let text: ReturnType<typeof describeNotification>;
      try {
        text = describeNotification(n, { timeZone: row.settings?.time_zone, filterProfanity: row.filter_profanity });
      } catch (error) {
        console.error("couldn't describe notification", n.id, error);
        continue;
      }
      if (wants(prefs, n.kind, "push")) {
        for (const device of row.devices) {
          if (retry && !retry.push.includes(device.token)) continue;
          if (device.platform === "android") {
            androids.push({ id: n.id, push: { fid: device.token, data: {
              title: text.title,
              ...(text.body ? { body: text.body } : {}),
              href: text.href,
              id: n.id,
              kind: n.kind,
              // The name of a group can hold somebody's id. To the app it only has to be the same each time.
              group: n.group_key ? scrambled(n.group_key, device.token) : n.id,
              reader: scrambled(n.user_id, device.token),
            } } });
          } else {
            iphones.push({ id: n.id, push: {
              token: device.token,
              environment: device.environment,
              title: text.title,
              body: text.body,
              badge: row.unread,
              threadId: n.group_key ?? n.club_id ?? n.kind,
              data: { href: text.href, notification_id: n.id },
            } });
          }
        }
      }
      if (canEmail && row.email && wants(prefs, n.kind, "email") && (!retry || retry.email)) {
        emails.push({
          id: n.id,
          sent: sendEmail({ to: row.email, title: text.title, body: text.body, url: `${site}${text.href}`, settingsUrl: `${site}/settings#notifications` }),
        });
      }
    }

    // A service without its key sends nothing, and owes nothing.
    const [appleResults, googleResults, emailResults] = await Promise.all([
      apns ? sendPushes(apns, iphones.map((one) => one.push)) : Promise.resolve([]),
      fcm ? sendAndroid(fcm, androids.map((one) => one.push)) : Promise.resolve([]),
      Promise.all(emails.map((e) => e.sent)),
    ]);

    const owed = new Map<string, Owed>();
    const owe = (id: string) => {
      let o = owed.get(id);
      if (!o) owed.set(id, (o = { id, email: false, push: [] }));
      return o;
    };
    const gone = new Set<string>();
    const pushResults = [
      ...appleResults.map((result, i) => ({ result, id: iphones[i].id, token: iphones[i].push.token })),
      ...googleResults.map((result, i) => ({ result, id: androids[i].id, token: androids[i].push.fid })),
    ];
    for (const { result, id, token } of pushResults) {
      if (result === "sent") report.pushed++;
      else if (result === "gone") gone.add(token);
      else if (result === "failed") owe(id).push.push(token);
    }
    emailResults.forEach((result, i) => {
      if (result === "sent") report.emailed++;
      else if (result === "failed") owe(emails[i].id).email = true;
    });

    if (owed.size > 0) {
      const { data: requeued, error: retryError } = await admin.rpc("retry_notification_deliveries", { p_items: [...owed.values()] });
      if (retryError) console.error("couldn't queue notification retries", retryError.message);
      else report.retrying += typeof requeued === "number" ? requeued : 0;
    }
    // In small batches: the tokens go in the request URL.
    const goneTokens = [...gone];
    for (let i = 0; i < goneTokens.length; i += 50) {
      const { error: pruneError } = await admin.from("push_devices").delete().in("token", goneTokens.slice(i, i + 50));
      if (pruneError) console.warn("couldn't remove expired push devices", pruneError.message);
    }
    if (rows.length < 200) break;
  }
  return report;
}
