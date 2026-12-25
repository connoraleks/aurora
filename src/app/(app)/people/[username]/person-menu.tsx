"use client";

import { useState } from "react";
import { respondFriendAction } from "@/app/(app)/friends/actions";
import { BlockPerson } from "@/components/block-person";
import { ReportForm } from "@/components/report-button";
import { AskFirst } from "@/components/ui/ask-first";
import { MoreMenu, MoreMenuDivider, MoreMenuItem } from "@/components/ui/more-menu";

/**
 * The three-dot menu on someone else's profile: Unfriend (once you are friends) and Block,
 * which both ask first, and Report. They used to be full-size buttons beside Add friend and at the foot of the page;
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
  // One question at a time: picking another row takes its place.
  const [asking, ask] = useState<"unfriend" | "block" | "report" | null>(null);
  const close = () => ask(null);
  return (
    <>
      <MoreMenu label={`More for ${person.display_name}`} className="size-10 border border-line">
        {friendshipId && (
          <>
            <MoreMenuItem onSelect={() => ask("unfriend")}>Unfriend</MoreMenuItem>
            <MoreMenuDivider />
          </>
        )}
        <MoreMenuItem danger onSelect={() => ask("block")}>
          Block
        </MoreMenuItem>
        <MoreMenuItem danger onSelect={() => ask("report")}>
          Report
        </MoreMenuItem>
      </MoreMenu>
      {asking === "unfriend" && friendshipId && (
        <AskFirst
          question={`Unfriend ${person.display_name}?`}
          detail="They aren't told, and you can add them again later."
          confirmLabel="Unfriend"
          danger
          action={respondFriendAction}
          fields={{ friendshipId, op: "remove", username: person.username }}
          onCancel={close}
        />
      )}
      {asking === "block" && <BlockPerson person={person} onCancel={close} />}
      {asking === "report" && (
        <div className="basis-full">
          <ReportForm subjectType="user" subjectId={person.id} onCancel={close} />
        </div>
      )}
    </>
  );
}
