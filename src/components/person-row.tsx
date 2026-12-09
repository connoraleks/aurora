import Link from "next/link";
import type { ReactNode } from "react";
import { Avatar } from "@/components/ui/avatar";
import type { PersonSummary } from "@/lib/data";

export function PersonRow({ person, children }: { person: PersonSummary; children?: ReactNode }) {
  return (
    <li className="flex items-center gap-3 py-3">
      <Link href={`/people/${person.username}`} className="flex min-w-0 flex-1 items-center gap-3 hover:text-accent">
        <Avatar name={person.display_name} src={person.avatar_url} size="sm" />
        <span className="flex min-w-0 flex-col">
          <span className="truncate text-sm font-medium">{person.display_name}</span>
          <span className="truncate text-xs text-ink-faint">@{person.username}</span>
        </span>
      </Link>
      {children && <span className="flex shrink-0 gap-1">{children}</span>}
    </li>
  );
}
