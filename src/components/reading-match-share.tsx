"use client";

import { useState } from "react";
import { HeaderPictureButton } from "@/components/header-picture";
import { NameSwitch, SharePicturePanel } from "@/components/share-picture";
import { READING_MATCH_SHARE } from "@/domain/reading-match";
import { shareCardFileName } from "@/domain/share-card";

/** "Reading match" on a friend's page: how well your ratings match theirs. It names nobody unless you switch names on. */
export function ReadingMatchShare({ friendId }: { friendId: string }) {
  const [named, setNamed] = useState(false);
  return (
    <HeaderPictureButton label={READING_MATCH_SHARE.label} size="md">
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
