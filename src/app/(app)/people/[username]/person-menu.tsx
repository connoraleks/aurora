"use client";

import { useState } from "react";
import { createPortal } from "react-dom";
import { respondFriendAction } from "@/app/(app)/friends/actions";
import { BlockPerson } from "@/components/block-person";
import { PANEL } from "@/components/header-picture";
import { ReportForm } from "@/components/report-button";
import { AskFirst } from "@/components/ui/ask-first";
import { MoreMenu, MoreMenuDivider, MoreMenuItem } from "@/components/ui/more-menu";

/**
 * The three-dot menu on someone else's profile: Unfriend (once you are friends) and Block,
 * which both ask first, and Report. The questions and the form open under the header
 * (`HeaderPictureSlot`): beside the picture they would squeeze the name. The iPhone app keeps
 * them in a menu too. On a phone it sits in the header card's top corner, else after the buttons.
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
  const [asking, setAsking] = useState<"unfriend" | "block" | "report" | null>(null);
  const [panel, setPanel] = useState<HTMLElement | null>(null);
  const ask = (what: "unfriend" | "block" | "report") => {
    setPanel(document.getElementById(PANEL));
    setAsking(what);
  };
  const close = () => setAsking(null);
  return (
    <>
      <div className="absolute top-card right-card sm:static">
        <MoreMenu label={`More for ${person.display_name}`} className="size-10 border border-line sm:size-8">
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
      </div>
      {panel &&
        createPortal(
          <>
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
            {asking === "report" && <ReportForm subjectType="user" subjectId={person.id} onCancel={close} />}
          </>,
          panel,
        )}
    </>
  );
}
