import type { ReactNode } from "react";

/** A person's name over their @username, or over a `note` in its place, cut short where a row runs out of room. */
export function PersonName({ name, username, note, className }: { name: ReactNode; username?: string; note?: ReactNode; className?: string }) {
  return (
    <span className={className ? `flex min-w-0 flex-col ${className}` : "flex min-w-0 flex-col"}>
      <span className="truncate text-sm font-medium">{name}</span>
      {note ? <span className="truncate text-xs text-ink-muted">{note}</span> : username && <span className="truncate text-xs text-ink-faint">@{username}</span>}
    </span>
  );
}
