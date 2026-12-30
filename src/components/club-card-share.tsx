"use client";

import type { ReactNode } from "react";
import { HeaderPictureButton } from "@/components/header-picture";
import { SharePicturePanel, appLookNow } from "@/components/share-picture";
import { ButtonLink } from "@/components/ui/button";
import { CLUB_CARD, clubCardAlt } from "@/domain/club-card";
import { shareCardFileName } from "@/domain/share-card-files";

/**
 * "Club card" in the club's room: one picture of the club to share, with its emblem and motto,
 * what it has read and covers it has in common (src/domain/club-room.ts). It names nobody and
 * carries no link; an admin can go on to invite someone from here.
 */
export function ClubCardShare({ clubId, clubName, timeZone, canInvite, className, children }: { clubId: string; clubName: string; timeZone: string; canInvite: boolean; className: string; children: ReactNode }) {
  return (
    <HeaderPictureButton label={children} className={className}>
      {(close) => (
        <SharePicturePanel
          request={{
            endpoint: "/api/v1/share-card",
            payload: { kind: "club_card", clubId, tz: timeZone },
            fileName: shareCardFileName("club_card", clubName),
            alt: clubCardAlt(clubName),
          }}
          note={CLUB_CARD.note}
          footer={
            canInvite ? (
              <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 border-t border-line pt-3">
                <p className="text-sm text-ink-muted">{CLUB_CARD.invitePrompt}</p>
                <ButtonLink href={`/clubs/${clubId}/people#invite`} size="sm" variant="secondary">
                  {CLUB_CARD.inviteButton}
                </ButtonLink>
              </div>
            ) : undefined
          }
          startLook={appLookNow()}
          onDone={close}
        />
      )}
    </HeaderPictureButton>
  );
}
