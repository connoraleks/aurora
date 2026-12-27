import Link from "next/link";
import { FriendMenu } from "@/components/friend-menu";
import { Avatar } from "@/components/ui/avatar";
import { presenceCaption } from "@/domain/social";
import { firstName } from "@/domain/words";
import { cn } from "@/lib/cn";
import type { ReadingNowRow } from "@/lib/data";

/** A photo with the green "reading now" ring around it. */
export function PresenceAvatar({
  name,
  src,
  reading,
  size = "md",
}: {
  name: string;
  src?: string | null;
  reading: boolean;
  size?: "sm" | "md" | "lg";
}) {
  return (
    <span
      className={cn(
        "relative inline-flex shrink-0 rounded-full",
        reading && "ring-2 ring-success ring-offset-2 ring-offset-bg",
      )}
    >
      <Avatar name={name} src={src} size={size} />
      {reading && <span className="sr-only"> (reading now)</span>}
    </span>
  );
}

/** "Reading now": friends with a book open or a fresh log, as a row of ringed photos with what they're reading. */
export function ReadingNowStrip({ rows, className }: { rows: ReadingNowRow[]; className?: string }) {
  if (rows.length === 0) return null;
  return (
    <section aria-label="Reading now" className={cn("flex flex-col gap-3", className)}>
      <h2 className="flex items-center gap-2 text-xs font-semibold tracking-[0.2em] text-ink-faint uppercase">
        <span className="size-2 animate-pulse rounded-full bg-success" aria-hidden />
        Reading now
      </h2>
      <ul className="-mx-1 flex gap-3 overflow-x-auto px-1 pt-1 pb-2">
        {rows.map((r) => (
          <li key={r.user.id} className="shrink-0">
            <FriendMenu person={r.user} book={r.book}>
              <Link
                href={`/people/${r.user.username}`}
                className="glass flex w-56 items-center gap-3 rounded-2xl px-3 py-2.5 hover:border-line-strong"
              >
                <PresenceAvatar name={r.user.display_name} src={r.user.avatar_url} reading />
                <span className="flex min-w-0 flex-col">
                  <span className="truncate text-sm font-semibold text-ink">{firstName(r.user.display_name)}</span>
                  <span className="truncate text-xs text-ink-muted">{r.book.title}</span>
                  <span className="text-[11px] text-ink-faint">{presenceCaption(r)}</span>
                </span>
              </Link>
            </FriendMenu>
          </li>
        ))}
      </ul>
    </section>
  );
}
