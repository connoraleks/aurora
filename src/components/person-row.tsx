import Link from "next/link";
import type { ReactNode } from "react";
import { PresenceAvatar } from "@/components/reading-now";
import type { PersonSummary } from "@/lib/data";

export function PersonRow({ person, children, reading = false }: { person: PersonSummary; children?: ReactNode; reading?: boolean }) {
  return (
    <li className="flex items-center gap-3 py-3">
      <Link href={`/people/${person.username}`} className="flex min-w-0 flex-1 items-center gap-3 hover:text-accent">
        <PresenceAvatar name={person.display_name} src={person.avatar_url} size="sm" reading={reading} />
        <span className="flex min-w-0 flex-col">
          <span className="truncate text-sm font-medium">{person.display_name}</span>
          <span className="truncate text-xs text-ink-faint">@{person.username}</span>
        </span>
      </Link>
      {children && <span className="flex shrink-0 gap-1">{children}</span>}
    </li>
  );
}
