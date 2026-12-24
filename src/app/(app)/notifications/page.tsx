import type { Metadata } from "next";
import Link from "next/link";
import { MarkAllReadButton, NotificationList } from "@/components/notification-list";
import { Card, CardBody } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { toItems } from "@/domain/notifications";
import { getMyProfile } from "@/lib/data";
import { getMyNotifications, getNotifySettings } from "@/lib/notifications";

export const metadata: Metadata = { title: "Notifications" };

export default async function NotificationsPage() {
  const [rows, profile, settings] = await Promise.all([getMyNotifications(), getMyProfile(), getNotifySettings()]);
  const items = toItems(rows, { timeZone: settings.time_zone, filterProfanity: profile?.filter_profanity ?? true });
  const unread = items.filter((i) => i.unread).length;

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-6">
      <PageHeader
        eyebrow="Notifications"
        title={unread > 0 ? <>{unread} <em>new</em></> : <>All <em>caught up</em></>}
        actions={unread > 0 ? <MarkAllReadButton /> : undefined}
      />
      {items.length === 0 ? (
        <EmptyState title="Nothing yet">
          Replies, club posts you can read without spoilers, meetings, votes and friend requests show up here.
        </EmptyState>
      ) : (
        <Card>
          {/* Each row is padded 8px for its hover fill: the card gives the rest of the usual padding. */}
          <div className="p-[calc(var(--spacing-card)-0.5rem)]">
            <NotificationList items={items} />
          </div>
        </Card>
      )}
      <p className="text-center text-sm text-ink-muted">
        Choose what reaches your phone and inbox in{" "}
        <Link href="/settings#notifications" className="underline underline-offset-2 hover:text-ink">
          Settings
        </Link>
        .
      </p>
    </div>
  );
}
