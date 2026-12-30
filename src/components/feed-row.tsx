import Link from "next/link";
import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

/**
 * One row of Friends > Activity: a picture (the book, the person, the trophy) that starts level
 * with who did what, and what goes under that. Every kind of row is made of this and the parts
 * below, so they line up and read alike.
 */
export function FeedRow({
  picture,
  className,
  as: Tag = "li",
  children,
  ...marks
}: {
  picture: ReactNode;
  className?: string;
  as?: "li" | "div";
  children: ReactNode;
  /** Where a cheer notification lands (CheerFocus). */
  "data-cheer-row"?: boolean;
}) {
  return (
    <Tag {...marks} className={cn("flex items-start gap-3 py-3 text-sm", className)}>
      {picture}
      <span className="flex min-w-0 flex-1 flex-col gap-1.5">{children}</span>
    </Tag>
  );
}

/** A name or a title in a row's line, which opens it. */
export function FeedLink({ href, children }: { href: string; children: ReactNode }) {
  return (
    <Link href={href} className="font-semibold text-ink hover:text-accent">
      {children}
    </Link>
  );
}

/** "Ana finished Dune": who, what they did, and what comes after it. FeedLine in the iPhone app. */
export function FeedLine({
  user,
  mine = false,
  did,
  children,
}: {
  user: { username: string; display_name: string };
  /** The reader's own: "You". */
  mine?: boolean;
  did: ReactNode;
  children?: ReactNode;
}) {
  return (
    <span>
      {mine ? <span className="font-semibold text-ink">You</span> : <FeedLink href={`/people/${user.username}`}>{user.display_name}</FeedLink>} <span className="text-ink-muted">{did}</span>
      {children && <> {children}</>}
    </span>
  );
}

/** When it happened: `time` is `at` in words. */
export function FeedTime({ at, time }: { at: string; time: string }) {
  return (
    <time dateTime={at} className="text-xs text-ink-faint">
      {time}
    </time>
  );
}
