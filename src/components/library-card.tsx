"use client";

import { useState } from "react";
import { HeaderPictureButton } from "@/components/header-picture";
import { PublicPageSwitch } from "@/components/public-page-switch";
import { NameSwitch, SharePicturePanel, pictureChoice } from "@/components/share-picture";
import { CHECKOUT_CARD } from "@/domain/checkout-card";
import { libraryCardLinkPath, libraryCardNote, shareCardFileName } from "@/domain/share-card";

/**
 * "Library card" on your own page: one picture of it to share, with your bookplate, your
 * Top 8, your reader portrait's headline and the address of your page. It names its
 * reader, so the switch to leave the name off sits right on it. Its
 * back is a checkout card with the latest finishes stamped in (src/domain/checkout-card.ts).
 */
export function LibraryCardShare({
  username,
  timeZone,
  publicPage,
  shelfVisibility,
}: {
  username: string;
  timeZone: string;
  /** Whether anyone can open the page the card points to. Null until that setting exists on the server. */
  publicPage: boolean | null;
  shelfVisibility: string;
}) {
  const [named, setNamed] = useState(true);
  const [side, setSide] = useState<"front" | "back">("front");
  const back = side === "back";
  return (
    <HeaderPictureButton label="Library card">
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
          onDone={close}
        />
      )}
    </HeaderPictureButton>
  );
}
