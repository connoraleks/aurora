"use client";

import { useState } from "react";
import { blockAction, respondFriendAction } from "@/app/(app)/friends/actions";
import { ReportForm } from "@/components/report-button";
import { MoreMenu, MoreMenuDivider, MoreMenuItem, MoreMenuSubmit } from "@/components/ui/more-menu";

/**
 * The three-dot menu on someone else's profile: Unfriend (once you are friends), Block and
 * Report. They used to be full-size buttons beside Add friend and at the foot of the page;
 * the iPhone app keeps them in a menu too.
 */
export function PersonMenu({
  person,
  friendshipId,
}: {
  person: { id: string; username: string; display_name: string };
  /** Set when the two of you are friends: the menu then offers Unfriend. */
  friendshipId: string | null;
}) {
  const [reporting, setReporting] = useState(false);
  return (
    <>
      <MoreMenu label={`More for ${person.display_name}`} className="size-10 border border-line">
        {friendshipId && (
          <>
            <form action={respondFriendAction}>
              <input type="hidden" name="friendshipId" value={friendshipId} />
              <input type="hidden" name="op" value="remove" />
              <input type="hidden" name="username" value={person.username} />
              <MoreMenuSubmit>Unfriend</MoreMenuSubmit>
            </form>
            <MoreMenuDivider />
          </>
        )}
        <form action={blockAction}>
          <input type="hidden" name="userId" value={person.id} />
          <input type="hidden" name="op" value="block" />
          <MoreMenuSubmit danger>Block</MoreMenuSubmit>
        </form>
        <MoreMenuItem danger onSelect={() => setReporting(true)}>
          Report
        </MoreMenuItem>
      </MoreMenu>
      {reporting && (
        <div className="basis-full">
          <ReportForm subjectType="user" subjectId={person.id} onCancel={() => setReporting(false)} />
        </div>
      )}
    </>
  );
}
