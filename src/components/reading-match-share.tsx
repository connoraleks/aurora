"use client";

import { useState, type ReactNode } from "react";
import { HeaderPictureButton } from "@/components/header-picture";
import { NameSwitch, SharePicturePanel } from "@/components/share-picture";
import { READING_MATCH_SHARE } from "@/domain/reading-match";
import { shareCardFileName } from "@/domain/share-card-files";

/** "Reading match" on a friend's page: how well your ratings match theirs. It names nobody unless you switch names on. `children`: its icon. */
export function ReadingMatchShare({ friendId, className, children }: { friendId: string; className: string; children: ReactNode }) {
  const [named, setNamed] = useState(false);
  return (
    <HeaderPictureButton
      className={className}
      label={
        <>
          {children}
          {READING_MATCH_SHARE.label}
        </>
      }
    >
      {(close) => (
        <SharePicturePanel
          request={{
            endpoint: "/api/v1/share-card",
            payload: { kind: "reading_match", friendId, named },
            linkPath: "/",
            fileName: shareCardFileName("reading_match"),
            alt: READING_MATCH_SHARE.alt,
          }}
          options={<NameSwitch label={READING_MATCH_SHARE.names} on={named} onChange={setNamed} />}
          note={named ? READING_MATCH_SHARE.noteNamed : READING_MATCH_SHARE.note}
          onDone={close}
        />
      )}
    </HeaderPictureButton>
  );
}
