"use client";

import { useState } from "react";
import { setClubBookStatusAction } from "@/app/(app)/clubs/actions";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";

/** "Mark finished" on the club's current book (admins): asks first, since it ends the book for the whole club. */
export function MarkFinished({ clubId, clubBookId, title }: { clubId: string; clubBookId: string; title: string }) {
  const [asking, setAsking] = useState(false);
  if (!asking) {
    return (
      <Button size="sm" variant="secondary" onClick={() => setAsking(true)}>
        Mark finished
      </Button>
    );
  }
  return (
    <AskFirst
      question={`Mark ${title} finished?`}
      detail="It moves to the club's finished books for everyone."
      confirmLabel="Mark finished"
      action={setClubBookStatusAction}
      fields={{ clubId, clubBookId, status: "finished" }}
      onCancel={() => setAsking(false)}
    />
  );
}
