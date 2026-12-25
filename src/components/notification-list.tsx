"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { markNotificationsReadAction } from "@/app/(app)/notifications/actions";
import type { NotificationItem } from "@/domain/notifications";
import { cn } from "@/lib/cn";

/**
 * Rows of notifications: a dot when unread, the title, a muted line, and a short age.
 * `dismissible` (Home's New for you) adds a small button per row that marks it read, so the row
 * leaves the card and the bell and tab dots clear with it.
 */
export function NotificationList({
  items,
  className,
  dismissible = false,
}: {
  items: NotificationItem[];
  className?: string;
  dismissible?: boolean;
}) {
  const router = useRouter();
  const [, start] = useTransition();
  const [dismissed, setDismissed] = useState<ReadonlySet<string>>(new Set());
  const dismiss = (id: string) => {
    setDismissed((prev) => new Set(prev).add(id));
    start(async () => {
      await markNotificationsReadAction([id]);
      router.refresh();
    });
  };
  return (
    <ul className={cn("flex flex-col", className)}>
      {items
        .filter((item) => !dismissed.has(item.id))
        .map((item) => (
          <li key={item.id} className={cn(dismissible && "group relative")}>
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
                <span
                  className={cn("block text-sm leading-snug", item.unread ? "font-medium text-ink" : "text-ink-muted")}
                >
                  {item.unread && <span className="sr-only">New: </span>}
                  {item.title}
                </span>
                {item.body && <span className="mt-0.5 block truncate text-sm text-ink-muted">{item.body}</span>}
              </span>
              <span className={cn("shrink-0 pt-0.5 text-xs text-ink-faint tabular-nums", dismissible && "pr-8")}>
                {item.age}
              </span>
            </Link>
            {dismissible && (
              <button
                type="button"
                onClick={() => dismiss(item.id)}
                aria-label={`Mark read: ${item.title}`}
                title="Mark read"
                // Its strokes end where "Mark all read" ends in the card's title line (8px in).
                className="absolute top-1.5 -right-1 grid size-8 place-items-center rounded-full text-ink-faint hover:bg-surface-sunken hover:text-ink focus-visible:outline-2 focus-visible:outline-accent"
              >
                <svg
                  aria-hidden
                  viewBox="0 0 16 16"
                  className="size-3.5"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="1.8"
                  strokeLinecap="round"
                >
                  <path d="M4 4l8 8M12 4l-8 8" />
                </svg>
              </button>
            )}
          </li>
        ))}
    </ul>
  );
}

export function MarkAllReadButton() {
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
      className="text-sm text-ink-muted hover:text-ink disabled:opacity-(--faded)"
    >
      {pending ? "Marking…" : "Mark all read"}
    </button>
  );
}
