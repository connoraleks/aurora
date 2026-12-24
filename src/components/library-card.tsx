"use client";

import { useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { PublicPageSwitch } from "@/components/public-page-switch";
import { ShareLinkButton } from "@/components/share-link-button";
import { SharePicturePanel } from "@/components/share-picture";
import { PROFILE_LINK_LABEL, PROFILE_LINK_PROMPT, libraryCardLinkPath, libraryCardNote, shareCardFileName } from "@/domain/share-card";

const PANEL = "library-card-panel";

/**
 * "Library card" on your own page: one picture of it to share, with your bookplate, your
 * Top 8, your reader portrait's headline and the address of your page. It is the one share
 * picture that names its reader, so the switch to leave the name off sits right on it. The
 * page's plain link is shared from here too, under the picture.
 *
 * The button sits with the page's other buttons; the picture opens in `LibraryCardSlot`,
 * under the header, where it has the page's width instead of squeezing the name beside it.
 */
export function LibraryCardShare({
  username,
  displayName,
  timeZone,
  publicPage,
  shelfVisibility,
  className,
  children,
}: {
  username: string;
  displayName: string;
  timeZone: string;
  /** Whether anyone can open the page the card points to. Null until that setting exists on the server. */
  publicPage: boolean | null;
  shelfVisibility: string;
  className: string;
  /** The button's icon and words. */
  children: ReactNode;
}) {
  const [slot, setSlot] = useState<HTMLElement | null>(null);
  const [named, setNamed] = useState(true);
  return (
    <>
      <button type="button" className={className} onClick={() => setSlot(slot ? null : document.getElementById(PANEL))} aria-expanded={slot != null} aria-controls={PANEL}>
        {children}
      </button>
      {slot &&
        createPortal(
          <SharePicturePanel
            request={{
              endpoint: "/api/v1/share-card",
              payload: { kind: "library_card", tz: timeZone, named },
              linkPath: libraryCardLinkPath(username, named),
              fileName: shareCardFileName("library_card"),
              alt: named ? "Your library card, with your name, on a picture to share" : "Your library card, without your name, on a picture to share",
            }}
            options={
              <div className="flex flex-col gap-3">
                <label className="flex min-h-11 items-center gap-3 text-sm text-ink">
                  <input type="checkbox" role="switch" checked={named} onChange={(e) => setNamed(e.target.checked)} className="size-5 shrink-0 accent-accent" />
                  <span className="min-w-0">Show my name</span>
                </label>
                {/* The card with your name has your page's address on it: without this, it leads to a sign-in. */}
                {publicPage != null && <PublicPageSwitch initial={publicPage} shelfVisibility={shelfVisibility} />}
              </div>
            }
            note={libraryCardNote(named)}
            footer={
              <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 border-t border-line pt-3">
                <p className="text-sm text-ink-muted">{PROFILE_LINK_PROMPT}</p>
                <ShareLinkButton path={`/people/${username}`} title={`${displayName}'s books`} label={PROFILE_LINK_LABEL} />
              </div>
            }
            onDone={() => setSlot(null)}
          />,
          slot,
        )}
    </>
  );
}

/**
 * Where the library card opens: under the page's header. Empty until then. On a phone the
 * buttons' row hangs over the card's padding, so the panel starts that much further down.
 */
export function LibraryCardSlot() {
  return <div id={PANEL} className="mt-[calc(var(--spacing-card)*2)] empty:hidden sm:mt-4" />;
}
