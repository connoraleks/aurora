import Link from "next/link";
import type { ReactNode } from "react";
import { PresenceAvatar } from "@/components/reading-now";
import type { PersonSummary } from "@/lib/data";

/** A person with their @username, or `note` in its place (why they're here: "Friend request", "In Cozy Mysteries"). */
export function PersonRow({
  person,
  children,
  reading = false,
  note,
}: {
  person: PersonSummary;
  children?: ReactNode;
  reading?: boolean;
  note?: string;
}) {
  return (
    <li className="flex items-center gap-3 py-3">
      <Link href={`/people/${person.username}`} className="flex min-w-0 flex-1 items-center gap-3 hover:text-accent">
        <PresenceAvatar name={person.display_name} src={person.avatar_url} size="sm" reading={reading} />
        <span className="flex min-w-0 flex-col">
          <span className="truncate text-sm font-medium">{person.display_name}</span>
          <span className={note ? "truncate text-xs text-ink-muted" : "truncate text-xs text-ink-faint"}>{note ?? `@${person.username}`}</span>
        </span>
      </Link>
      {children && <span className="flex shrink-0 gap-1">{children}</span>}
    </li>
  );
}
