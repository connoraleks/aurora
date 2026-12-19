"use client";

import { useState, useTransition } from "react";
import { ShareLinkButton } from "@/components/share-link-button";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { dismissInvitePromptAction } from "@/app/(app)/home/actions";

/**
 * Home's "Invite a friend or your club" card, shown after a reader's first log (see
 * showsInvitePrompt). It stays until it's closed (which puts it away on every device) or the
 * reader has a friend and a club. The iPhone app has the same card (InvitePromptCard).
 */
export function InvitePrompt({ username, club }: { username: string; club: { kind: "invite"; clubId: string } | { kind: "start" } | null }) {
  const [hidden, setHidden] = useState(false);
  const [, startTransition] = useTransition();
  if (hidden) return null;

  function done() {
    setHidden(true);
    startTransition(() => void dismissInvitePromptAction());
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle>Reading&apos;s better together</CardTitle>
        <button type="button" onClick={done} aria-label="Hide invite card" className="rounded-full p-1 text-ink-faint hover:text-ink">
          <svg aria-hidden viewBox="0 0 16 16" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
            <path d="M4 4l8 8M12 4l-8 8" />
          </svg>
        </button>
      </CardHeader>
      <CardBody className="flex flex-col gap-4 pt-2">
        <p className="text-ink-muted">
          Bring a friend or your whole club along. They can log however they read: paper, e-reader or audiobook.
        </p>
        <div className="flex flex-wrap gap-2">
          <ShareLinkButton
            path={`/people/${username}`}
            title="Add me on Book Worms"
            label="Invite a friend"
            variant="primary"
          />
          {club?.kind === "invite" && (
            <ButtonLink href={`/clubs/${club.clubId}/people#invite`} size="sm" variant="secondary">
              Invite your club
            </ButtonLink>
          )}
          {club?.kind === "start" && (
            <ButtonLink href="/clubs/new" size="sm" variant="secondary">
              Start a club
            </ButtonLink>
          )}
        </div>
      </CardBody>
    </Card>
  );
}
