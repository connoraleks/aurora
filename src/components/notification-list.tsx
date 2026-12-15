"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useTransition } from "react";
import { markNotificationsReadAction } from "@/app/(app)/notifications/actions";
import type { NotificationItem } from "@/domain/notifications";
import { cn } from "@/lib/cn";

/** Rows of notifications: a dot when unread, the title, a muted line, and a short age. */
export function NotificationList({
  items,
  className,
  dismissible = false,
}: {
  items: NotificationItem[];
  className?: string;
  /** Home's "New for you": each unread row gets a × that marks it read (it stays in the bell). */
  dismissible?: boolean;
}) {
  const router = useRouter();
  const [, start] = useTransition();
  return (
    <ul className={cn("flex flex-col", className)}>
      {items.map((item) => (
        <li key={item.id} className="group relative">
          <Link
            href={item.href}
            onClick={() => {
              if (item.unread) void markNotificationsReadAction([item.id]);
            }}
            className="flex min-h-[52px] items-start gap-3 rounded-xl px-2 py-2.5 hover:bg-surface-sunken"
          >
            <span
              aria-hidden
              className={cn("mt-1.5 size-2 shrink-0 rounded-full", item.unread ? "bg-accent" : "bg-transparent")}
            />
            <span className="min-w-0 flex-1">
              <span className={cn("block text-sm leading-snug", item.unread ? "font-medium text-ink" : "text-ink-muted")}>
                {item.unread && <span className="sr-only">New: </span>}
                {item.title}
              </span>
              {item.body && <span className="mt-0.5 block truncate text-sm text-ink-muted">{item.body}</span>}
            </span>
            <span className={cn("shrink-0 pt-0.5 text-xs text-ink-faint tabular-nums", dismissible && item.unread && "mr-9")}>{item.age}</span>
          </Link>
          {dismissible && item.unread && (
            <button
              type="button"
              aria-label={`Mark read: ${item.title}`}
              onClick={() =>
                start(async () => {
                  await markNotificationsReadAction([item.id]);
                  router.refresh();
                })
              }
              className="absolute top-1.5 right-1 grid size-11 place-items-center rounded-full text-ink-faint hover:bg-surface-sunken hover:text-ink"
            >
              <span aria-hidden>×</span>
            </button>
          )}
        </li>
      ))}
    </ul>
  );
}

export function MarkAllReadButton({ label = "Mark all read", className }: { label?: string; className?: string } = {}) {
  const router = useRouter();
  const [pending, start] = useTransition();
  return (
    <button
      type="button"
      disabled={pending}
      onClick={() =>
        start(async () => {
          await markNotificationsReadAction();
          router.refresh();
        })
      }
      className={cn(className ?? "text-sm text-ink-muted hover:text-ink", "disabled:opacity-60")}
    >
      {pending ? "Marking…" : label}
    </button>
  );
}
