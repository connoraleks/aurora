import Link from "next/link";
import type { ReactNode } from "react";
import { PersonName } from "@/components/person-name";
import { PresenceAvatar } from "@/components/reading-now";
import type { PersonSummary } from "@/lib/data";

/**
 * A person with their @username, or `note` in its place (why they're here: "Friend request", "In
 * Cozy Mysteries"). When the name and the buttons don't fit on one line, the buttons go under the
 * name instead of cutting it short, as in the iPhone app (PersonRowView).
 */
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
    // Indented by the picture and its gap, which the link takes back: buttons on their own line start under the name.
    <li className="flex flex-wrap items-center gap-x-3 gap-y-2 py-3 pl-10">
      <Link href={`/people/${person.username}`} className="-ml-10 flex max-w-[calc(100%+2.5rem)] min-w-0 flex-auto items-center gap-3 hover:text-accent">
        <PresenceAvatar name={person.display_name} src={person.avatar_url} size="sm" reading={reading} />
        <PersonName name={person.display_name} username={person.username} note={note} />
      </Link>
      {children && <span className="flex shrink-0 gap-1">{children}</span>}
    </li>
  );
}
