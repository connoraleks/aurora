"use client";

import { useState, type ReactNode } from "react";
import { HeaderPictureButton } from "@/components/header-picture";
import { PublicPageSwitch } from "@/components/public-page-switch";
import { ShareLinkButton } from "@/components/share-link-button";
import { NameSwitch, SharePicturePanel, appLookNow, pictureChoice } from "@/components/share-picture";
import { CHECKOUT_CARD } from "@/domain/checkout-card";
import { PROFILE_LINK_LABEL, PROFILE_LINK_PROMPT, libraryCardLinkPath, libraryCardNote } from "@/domain/share-card";
import { shareCardFileName } from "@/domain/share-card-files";

/**
 * "Library card" on your own page: one picture of it to share, with your bookplate, your
 * Top 8, your reader portrait's headline and the address of your page. It names its
 * reader, so the switch to leave the name off sits right on it. Its back is a checkout card
 * with the latest finishes stamped in (src/domain/checkout-card.ts). The page's plain link
 * is shared from here too, under the picture. It is drawn in your theme's colors
 * (src/domain/card-theme.ts) and opens in Night or Paper, whichever your app is in.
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
  const [named, setNamed] = useState(true);
  const [side, setSide] = useState<"front" | "back">("front");
  const back = side === "back";
  return (
    <HeaderPictureButton label={children} className={className}>
      {(close) => (
        <SharePicturePanel
          request={{
            endpoint: "/api/v1/share-card",
            payload: { kind: back ? "checkout_card" : "library_card", tz: timeZone, named },
            linkPath: libraryCardLinkPath(username, named),
            fileName: shareCardFileName(back ? "checkout_card" : "library_card"),
            alt: back ? CHECKOUT_CARD.alt : named ? "Your library card, with your name, on a picture to share" : "Your library card, without your name, on a picture to share",
          }}
          options={
            <div className="flex flex-col gap-3">
              <div className="flex flex-wrap gap-2" role="group" aria-label={CHECKOUT_CARD.sides}>
                {(["front", "back"] as const).map((s) => (
                  <button key={s} type="button" aria-pressed={side === s} onClick={() => setSide(s)} className={pictureChoice(side === s)}>
                    {CHECKOUT_CARD[s]}
                  </button>
                ))}
              </div>
              <NameSwitch label="Show my name" on={named} onChange={setNamed} />
              {/* The card with your name has your page's address on it: without this, it leads to a sign-in. */}
              {publicPage != null && <PublicPageSwitch initial={publicPage} shelfVisibility={shelfVisibility} />}
            </div>
          }
          note={back ? (named ? CHECKOUT_CARD.note : CHECKOUT_CARD.noteNameless) : libraryCardNote(named)}
          footer={
            <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 border-t border-line pt-3">
              <p className="text-sm text-ink-muted">{PROFILE_LINK_PROMPT}</p>
              <ShareLinkButton path={`/people/${username}`} title={`${displayName}'s books`} label={PROFILE_LINK_LABEL} />
            </div>
          }
          startLook={appLookNow()}
          onDone={close}
        />
      )}
    </HeaderPictureButton>
  );
}
