import { Fragment } from "react";
import Link from "next/link";
import { BookCoverLink } from "@/components/book-links";
import { PersonLink } from "@/components/person-link";
import { Avatar } from "@/components/ui/avatar";
import type { WishlistOverlap } from "@/lib/data";

export interface WishClub {
  members: {
    user_id: string;
    profile: { username: string; display_name: string; avatar_url: string | null } | null;
  }[];
}

/**
 * One book the club wants: its cover, title and author, and the faces and names of who wants it.
 * On Club wishlists and on Next book vote, with what each page adds before and after it.
 */
export function WishedBook({ book: o, club, lists }: { book: WishlistOverlap; club: WishClub; lists: number }) {
  const people = o.wanted_by.map((id) => {
    const profile = club.members.find((m) => m.user_id === id)?.profile;
    return { id, username: profile?.username, name: profile?.display_name ?? "Member", src: profile?.avatar_url };
  });
  return (
    <>
      <BookCoverLink book={{ id: o.book_id, title: o.title, authors: o.authors, cover_url: o.cover_url }} className="w-10" />
      <span className="flex min-w-0 flex-1 flex-col gap-1">
        <Link href={`/books/${o.book_id}`} className="truncate font-medium hover:text-accent">
          {o.title}
        </Link>
        <span className="truncate text-sm text-ink-muted">{o.authors.join(", ")}</span>
        <span className="flex flex-wrap items-center gap-2">
          <span className="flex -space-x-1.5">
            {people.slice(0, 6).map((p) => (
              <Avatar key={p.id} name={p.name} src={p.src} size="sm" className="ring-2 ring-surface" />
            ))}
          </span>
          <span className="text-xs text-ink-faint">
            {o.wanted_count} of {lists} ·{" "}
            {people.map((p, i) => (
              <Fragment key={p.id}>
                {i > 0 && ", "}
                <PersonLink username={p.username} className="tap-target">
                  {p.name}
                </PersonLink>
              </Fragment>
            ))}
          </span>
        </span>
      </span>
    </>
  );
}
