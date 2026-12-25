"use client";

import Link from "next/link";
import type { ReactNode } from "react";
import { HoldMenu, menuItemClass } from "@/components/ui/hold-menu";

/**
 * What a friend offers wherever they show with what they're reading (Reading now on Home, the
 * Friends bar and list) when you hold them or right-click them. Same as `friendMenu` in the
 * iPhone app.
 */
export function FriendMenu({
  person,
  book,
  className,
  children,
}: {
  person: { username: string; display_name: string };
  /** The book they're on, or were on last. */
  book: { id: string } | null;
  className?: string;
  children: ReactNode;
}) {
  const profile = `/people/${person.username}`;
  return (
    <HoldMenu
      title={person.display_name}
      compact
      className={className}
      items={(close) => (
        <>
          <Link role="menuitem" href={profile} onClick={close} className={menuItemClass}>
            View profile
          </Link>
          <Link role="menuitem" href={`/messages/with/${person.username}`} prefetch={false} onClick={close} className={menuItemClass}>
            Message
          </Link>
          {book && (
            <Link role="menuitem" href={`/books/${book.id}`} onClick={close} className={menuItemClass}>
              View book
            </Link>
          )}
          <Link role="menuitem" href={`${profile}#guestbook`} onClick={close} className={menuItemClass}>
            Sign guestbook
          </Link>
        </>
      )}
    >
      {children}
    </HoldMenu>
  );
}
