"use client";

import { useState } from "react";
import { managePollAction } from "@/app/(app)/clubs/[clubId]/polls/actions";
import { AskFirst } from "@/components/ui/ask-first";
import { MoreMenu, MoreMenuDivider, MoreMenuItem, MoreMenuSubmit } from "@/components/ui/more-menu";

/**
 * A poll's three-dot menu, for whoever may manage it: close it, or delete it. Deleting asks
 * first, like every other delete (the iPhone app asks the same question).
 */
export function PollMenu({ clubId, pollId, question, open }: { clubId: string; pollId: string; question: string; open: boolean }) {
  const [deleting, setDeleting] = useState(false);
  return (
    <>
      {/* Closing and deleting wait behind the three dots, away from the options people tap to vote. */}
      <MoreMenu label={`More for the poll "${question}"`} className="-mt-1 -mr-1.5">
        {open && (
          <form action={managePollAction}>
            <input type="hidden" name="clubId" value={clubId} />
            <input type="hidden" name="pollId" value={pollId} />
            <input type="hidden" name="op" value="close" />
            <MoreMenuSubmit>Close poll</MoreMenuSubmit>
          </form>
        )}
        {open && <MoreMenuDivider />}
        <MoreMenuItem danger onSelect={() => setDeleting(true)}>
          Delete poll
        </MoreMenuItem>
      </MoreMenu>
      {deleting && (
        <AskFirst
          question="Delete this poll?"
          detail="Its votes go with it."
          confirmLabel="Delete poll"
          danger
          action={managePollAction}
          fields={{ clubId, pollId, op: "delete" }}
          onCancel={() => setDeleting(false)}
        />
      )}
    </>
  );
}
