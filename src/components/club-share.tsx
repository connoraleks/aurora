"use client";

import { useState, useTransition, type ReactNode } from "react";
import { shareClubLinkAction } from "@/app/(app)/clubs/share-actions";
import { ShareLinkButton } from "@/components/share-link-button";
import { SharePicturePanel, appLookNow } from "@/components/share-picture";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { CardHeader } from "@/components/ui/card";
import { ShareIcon } from "@/components/ui/menu-icons";
import { CLUB_SHARE, clubShowingAlt, showingPreview, type ClubShowing } from "@/domain/club-showing";
import { shareCardFileName } from "@/domain/share-card-files";

/**
 * A card's header with "Share" on its right, for what a club is voting on or has up next: a
 * picture, and a link that shows the books and lets someone join. The link is made (or your last
 * one found) on the first tap, and the panel opens under the header. `children` is the title;
 * `aside` is anything that stands before the button. Shown only where `sharesOn` says so.
 */
export function ClubShareHeader({ clubId, clubName, showing, aside, children }: { clubId: string; clubName: string; showing: ClubShowing; aside?: ReactNode; children: ReactNode }) {
  const [code, setCode] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [pending, start] = useTransition();

  function toggle() {
    if (open || code) return setOpen(!open);
    setError(null);
    start(async () => {
      const made = await shareClubLinkAction(clubId).catch(() => ({ code: undefined, error: undefined }));
      if (!made.code) return setError(made.error ?? CLUB_SHARE.problem);
      setCode(made.code);
      setOpen(true);
    });
  }

  const linkPath = `/join/${code}`;
  return (
    <>
      <CardHeader>
        {children}
        <span className="flex shrink-0 items-baseline gap-1">
          {aside}
          <Button size="sm" variant="secondary" aria-expanded={open} aria-busy={pending} onClick={toggle}>
            <ShareIcon className="size-4" />
            {CLUB_SHARE.button}
          </Button>
        </span>
      </CardHeader>
      <div aria-live="polite" className="px-card pt-4 empty:hidden">
        {error && <Alert tone="danger">{error}</Alert>}
      </div>
      {open && code && (
        <div className="px-card pt-4">
          <SharePicturePanel
            request={{
              endpoint: "/api/v1/share-card",
              payload: { kind: "club_showing", clubId },
              linkPath,
              fileName: shareCardFileName("club_showing", clubName),
              alt: clubShowingAlt(clubName, showing),
            }}
            note={CLUB_SHARE.note}
            footer={
              <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 border-t border-line pt-3">
                <p className="text-sm text-ink-muted">{CLUB_SHARE.linkPrompt}</p>
                <ShareLinkButton path={linkPath} title={showingPreview(clubName, showing).title} label={CLUB_SHARE.linkButton} />
              </div>
            }
            startLook={appLookNow()}
            onDone={() => setOpen(false)}
          />
        </div>
      )}
    </>
  );
}
