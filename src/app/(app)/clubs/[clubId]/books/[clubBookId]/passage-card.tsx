"use client";

import { useState } from "react";
import { Button, buttonClasses } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { Popover } from "@/components/ui/popover";
import { displayText } from "@/domain/moderation";
import { PASSAGE_REACTIONS, passagePlace, passageReaction, type Passage } from "@/domain/passages";
import { cn } from "@/lib/cn";
import { togglePassageReactionAction } from "./actions";
import type { CommentContext } from "./comment-item";
import { Composer } from "./composer";

function ReactionForm({ ctx, passageId, kind, on, children }: { ctx: CommentContext; passageId: string; kind: string; on: boolean; children: React.ReactNode }) {
  return (
    <form action={togglePassageReactionAction}>
      <input type="hidden" name="clubId" value={ctx.clubId} />
      <input type="hidden" name="clubBookId" value={ctx.clubBookId} />
      <input type="hidden" name="passageId" value={passageId} />
      <input type="hidden" name="kind" value={kind} />
      <input type="hidden" name="on" value={on ? "1" : "0"} />
      {children}
    </form>
  );
}

/**
 * One spot in the book that the club is talking about: the words (or the pages, the chapter),
 * the emoji people left on it in their reader or here, and the comments about it (`children`).
 */
export function PassageCard({ ctx, passage, children }: { ctx: CommentContext; passage: Passage; children?: React.ReactNode }) {
  const [writing, setWriting] = useState(false);
  const mine = new Set(passage.reactions.filter((r) => r.mine).map((r) => r.kind));
  return (
    <Card>
      <CardBody className="flex flex-col gap-4">
        {passage.quote ? (
          <blockquote className="border-l-2 border-accent pl-3 font-display text-[17px] leading-relaxed break-words whitespace-pre-line text-ink italic">
            “{displayText(passage.quote, ctx.filterProfanity)}”
          </blockquote>
        ) : (
          <h2 className="text-sm font-medium text-ink-muted">{passagePlace(passage, ctx.totalPages)}</h2>
        )}
        {children}
        <div className="flex flex-wrap items-center gap-2">
          {passage.reactions.map((r) => {
            const reaction = passageReaction(r.kind);
            if (!reaction) return null;
            return (
              <ReactionForm key={r.kind} ctx={ctx} passageId={passage.id} kind={r.kind} on={!r.mine}>
                <Button
                  type="submit"
                  size="sm"
                  variant="secondary"
                  // Pressed says it's yours; the name says which emoji and how many.
                  aria-pressed={r.mine}
                  aria-label={`${reaction.label} ${r.count}`}
                  // `glass` draws an edge of its own.
                  className={r.mine ? "border-accent!" : undefined}
                >
                  <span aria-hidden className="text-base leading-none">
                    {reaction.emoji}
                  </span>
                  <span aria-hidden className="tabular-nums">
                    {r.count}
                  </span>
                </Button>
              </ReactionForm>
            );
          })}
          <Popover
            ariaLabel="Add a reaction"
            align="left"
            floating
            panelClassName="grid w-[284px] grid-cols-6 gap-0 p-2"
            buttonClassName={cn(buttonClasses({ variant: "secondary", size: "sm" }), "tap-target w-10 px-0")}
            label={
              <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
                <path d="M10 4v12M4 10h12" />
              </svg>
            }
          >
            {PASSAGE_REACTIONS.map((r) => (
              <ReactionForm key={r.kind} ctx={ctx} passageId={passage.id} kind={r.kind} on={!mine.has(r.kind)}>
                <button
                  type="submit"
                  aria-label={r.label}
                  aria-pressed={mine.has(r.kind)}
                  title={r.label}
                  className={cn("grid size-11 place-items-center rounded-xl text-2xl transition-colors hover:bg-surface-sunken", mine.has(r.kind) && "bg-surface-sunken")}
                >
                  <span aria-hidden>{r.emoji}</span>
                </button>
              </ReactionForm>
            ))}
          </Popover>
          {!writing && (
            <Button size="sm" variant="ghost" onClick={() => setWriting(true)}>
              Comment
            </Button>
          )}
        </div>
        {writing && (
          <Composer
            clubId={ctx.clubId}
            clubBookId={ctx.clubBookId}
            viewerPercent={ctx.viewerPercent}
            chapters={ctx.chapters}
            totalPages={ctx.totalPages}
            passageId={passage.id}
            passageLabel={passage.label}
            focusOnOpen
            onDone={() => setWriting(false)}
          />
        )}
      </CardBody>
    </Card>
  );
}
