import Link from "next/link";
import { MarkAllReadButton, NotificationList } from "@/components/notification-list";
import { newForYouRows, toItems } from "@/domain/notifications";
import { getMyProfile } from "@/lib/data";
import { getMyNotifications, getNotifySettings } from "@/lib/notifications";

/**
 * Home's "New for you" card: unread notifications, newest first. Hidden when nothing is new.
 * `skipCheers` while Home's cheers line already shows your cheers.
 */
export async function NewForYou({ skipCheers = false }: { skipCheers?: boolean }) {
  const [rows, profile, settings] = await Promise.all([getMyNotifications(20), getMyProfile(), getNotifySettings()]);
  const unread = newForYouRows(rows, skipCheers);
  if (unread.length === 0) return null;
  const items = toItems(unread.slice(0, 5), {
    timeZone: settings.time_zone,
    filterProfanity: profile?.filter_profanity ?? true,
  });

  return (
    <section aria-labelledby="new-for-you" className="glass rounded-3xl p-[calc(var(--spacing-card)-0.5rem)]">
      <div className="mb-1 flex flex-wrap items-baseline justify-between gap-x-3 px-2">
        <h2 id="new-for-you" className="font-display text-xl font-semibold whitespace-nowrap text-ink">
          New for you
        </h2>
        <span className="flex items-baseline gap-3 whitespace-nowrap">
          <Link href="/notifications" className="tap-target text-sm text-ink-muted hover:text-ink">
            {unread.length} new{unread.length > items.length ? " · see all" : ""}
          </Link>
          <MarkAllReadButton />
        </span>
      </div>
      <NotificationList items={items} dismissible />
    </section>
  );
}
