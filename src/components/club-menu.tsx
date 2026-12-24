"use client";

import Link from "next/link";
import type { ReactNode } from "react";
import { HoldMenu, MenuDivider, menuItemClass } from "@/components/ui/hold-menu";
import { useQuickShelve } from "@/components/use-quick-shelve";
import { type ClubCard, clubMenuLinks, clubMenuReading } from "@/domain/club-cards";

/**
 * What a club's card offers when you hold it or right-click it: the club, its book, the
 * discussion and whatever else the card is showing, then logging the book without leaving the
 * page. Same as `clubMenu` in the iPhone app.
 */
export function ClubMenu({
  club,
  card,
  children,
}: {
  club: { id: string; name: string; canInvite: boolean };
  card: ClubCard | undefined;
  children: ReactNode;
}) {
  const shelve = useQuickShelve(card?.bookId ?? "");
  const reading = clubMenuReading(card);

  return (
    <HoldMenu
      title={club.name}
      onOpen={shelve.reset}
      compact
      className="h-full"
      items={(close) => (
        <>
          {clubMenuLinks(club.id, card).map((link) => (
            <Link key={link.href} role="menuitem" href={link.href} onClick={close} className={menuItemClass}>
              {link.label}
            </Link>
          ))}
          {/* Its status line outlives the choice: once added, the card says "log" underneath. */}
          {(reading || shelve.status || club.canInvite) && <MenuDivider />}
          {shelve.status ? (
            <p className="px-3 py-1.5 text-sm text-ink-muted" role="status">
              {shelve.status}
            </p>
          ) : reading === "log" ? (
            <Link role="menuitem" href={`/books/${card?.bookId}#log`} onClick={close} className={menuItemClass}>
              Log progress
            </Link>
          ) : reading === "start" ? (
            <button role="menuitem" type="button" onClick={() => shelve.add("reading", close)} className={menuItemClass}>
              Start reading
            </button>
          ) : null}
          {club.canInvite && (
            <Link role="menuitem" href={`/clubs/${club.id}/people#invite`} onClick={close} className={menuItemClass}>
              Invite people
            </Link>
          )}
        </>
      )}
    >
      {children}
    </HoldMenu>
  );
}
