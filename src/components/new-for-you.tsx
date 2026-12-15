import Link from "next/link";
import { MarkAllReadButton, NotificationList } from "@/components/notification-list";
import { toItems } from "@/domain/notifications";
import { getMyProfile } from "@/lib/data";
import { getMyNotifications, getNotifySettings } from "@/lib/notifications";

/** Home's "New for you" card: unread notifications, newest first. Hidden when nothing is new. */
export async function NewForYou() {
  const [rows, profile, settings] = await Promise.all([getMyNotifications(20), getMyProfile(), getNotifySettings()]);
  const unread = rows.filter((n) => !n.read_at);
  if (unread.length === 0) return null;
  const items = toItems(unread.slice(0, 5), { timeZone: settings.time_zone, filterProfanity: profile?.filter_profanity ?? true });

  return (
    <section aria-labelledby="new-for-you" className="glass rounded-3xl p-4 sm:p-5">
      <div className="mb-1 flex items-baseline justify-between gap-3 px-2">
        <h2 id="new-for-you" className="font-display text-xl font-semibold text-ink">
          New for you
        </h2>
        <span className="flex items-baseline gap-4">
          <Link href="/notifications" className="text-sm text-ink-muted hover:text-ink">
            {unread.length} new{unread.length > items.length ? " · see all" : ""}
          </Link>
          <MarkAllReadButton label="Clear" className="text-sm font-semibold text-accent hover:text-ink" />
        </span>
      </div>
      <NotificationList items={items} dismissible />
    </section>
  );
}
