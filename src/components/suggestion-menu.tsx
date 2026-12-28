"use client";

import Link from "next/link";
import { useActionState, useEffect, useState } from "react";
import {
  alreadyReadAction,
  dismissSuggestionAction,
  suggestToClubAction,
  undoDismissAction,
  type SuggestState,
} from "@/app/(app)/shelf/discover/actions";
import { PendingButton } from "@/components/ui/pending-button";
import { SaveForm } from "@/components/ui/save-form";
import type { Suggestion } from "@/domain/discovery";
import type { OpenRound } from "@/lib/discovery";
import { cn } from "@/lib/cn";

const itemClass =
  "w-full rounded-lg px-2 py-1.5 text-left text-sm text-ink-muted transition-colors hover:bg-surface-sunken hover:text-ink";

function BookFields({ item }: { item: Suggestion }) {
  return (
    <>
      {item.bookId && <input type="hidden" name="bookId" value={item.bookId} />}
      {item.clubId && <input type="hidden" name="clubId" value={item.clubId} />}
      <input type="hidden" name="candidate" value={JSON.stringify(item.candidate)} />
    </>
  );
}

const pagesOf = (item: Suggestion) => item.pages ?? item.candidate.pageCount;

/** "Not for me" choices. The reasons only show when they'd teach Discover something. */
function dismissChoices(item: Suggestion) {
  const author = item.candidate.authors[0];
  const pages = pagesOf(item);
  return [
    { mode: "never", reason: null, label: "Not interested", hint: "Don't suggest it again" },
    item.genres.length > 0 && {
      mode: "never",
      reason: "genre",
      label: "Not my kind of book",
      hint: "Fewer books like this",
    },
    pages &&
      pages >= 300 && { mode: "never", reason: "length", label: "Too long", hint: `Under ${pages} pages from now on` },
    author && { mode: "never", reason: "author", label: "Not this author", hint: `Nothing more by ${author}` },
    { mode: "later", reason: null, label: "Not now", hint: "Hide it for a month" },
  ].filter((c): c is { mode: string; reason: string | null; label: string; hint: string } => !!c);
}

/** Where "More like this" goes for a suggestion. */
export function moreLikeHref(item: Suggestion): string {
  const q = new URLSearchParams();
  if (item.bookId) q.set("book", item.bookId);
  if (item.candidate.openLibraryId) q.set("ol", item.candidate.openLibraryId);
  q.set("title", item.candidate.title);
  for (const a of item.candidate.authors.slice(0, 3)) q.append("author", a);
  return `/shelf/discover/like?${q.toString()}`;
}

function SuggestToClub({ item, round }: { item: Suggestion; round: OpenRound }) {
  const [state, action] = useActionState<SuggestState, FormData>(suggestToClubAction, {});
  if (state.ok || state.error)
    return (
      <p className={cn("px-2 py-1.5 text-sm", state.ok ? "text-accent" : "text-danger")}>{state.ok ?? state.error}</p>
    );
  return (
    <form action={action}>
      <BookFields item={item} />
      <input type="hidden" name="roundId" value={round.roundId} />
      <input type="hidden" name="clubName" value={round.clubName} />
      <PendingButton role="menuitem" type="submit" className={itemClass}>
        Suggest to {round.clubName}
      </PendingButton>
    </form>
  );
}

/**
 * Everything a card can do besides open and "Want to read", inside its ⋯ menu (CardMenu):
 * I've read it, More like this, "Not for me" with its reasons, and Suggest to a club.
 */
export function SuggestionActions({ item, rounds }: { item: Suggestion; rounds: OpenRound[] }) {
  const c = item.candidate;
  return (
    <>
      {!item.onShelf && !item.shelf && (
        <form action={alreadyReadAction}>
          <BookFields item={item} />
          <PendingButton role="menuitem" type="submit" className={itemClass}>
            I&apos;ve read it
          </PendingButton>
        </form>
      )}
      <Link role="menuitem" href={moreLikeHref(item)} className={itemClass}>
        More like this
      </Link>
      {rounds.map((r) => (
        <SuggestToClub key={r.roundId} item={item} round={r} />
      ))}
      {!item.whole && <p className="px-2 pt-2 pb-0.5 text-xs font-medium tracking-wide text-ink-faint uppercase">Not for me</p>}
      {(item.whole ? [] : dismissChoices(item)).map((choice) => (
        <SaveForm key={choice.label} action={dismissSuggestionAction} undo={undoDismissAction}>
          <input type="hidden" name="key" value={item.key} />
          <input type="hidden" name="title" value={c.title} />
          <input type="hidden" name="authors" value={JSON.stringify(c.authors)} />
          <input type="hidden" name="mode" value={choice.mode} />
          {choice.reason && <input type="hidden" name="reason" value={choice.reason} />}
          {choice.reason === "genre" && item.genres.map((g) => <input key={g} type="hidden" name="genre" value={g} />)}
          {choice.reason === "length" && <input type="hidden" name="pages" value={pagesOf(item) ?? ""} />}
          <PendingButton role="menuitem" type="submit" className={itemClass}>
            {choice.label}
            <span className="block text-xs text-ink-faint">{choice.hint}</span>
          </PendingButton>
        </SaveForm>
      ))}
    </>
  );
}

const SEEN_KEY = "bw.discover.seen";
const MAX_SEEN = 1500;
/** Whether this browser had never opened Discover when the page loaded. */
let firstVisit: boolean | undefined;

/**
 * A small dot on suggestions the reader hasn't been shown before. Kept in this browser
 * only. On the very first visit nothing is marked, since everything would be.
 */
export function NewDot({ itemKey }: { itemKey: string }) {
  const [isNew, setIsNew] = useState(false);
  useEffect(() => {
    let list: string[] = [];
    try {
      const raw = localStorage.getItem(SEEN_KEY);
      firstVisit ??= raw === null;
      const parsed: unknown = raw ? JSON.parse(raw) : [];
      list = Array.isArray(parsed) ? parsed.map(String) : [];
    } catch {
      return;
    }
    if (list.includes(itemKey)) return;
    // eslint-disable-next-line react-hooks/set-state-in-effect -- reads browser-only storage after mount
    if (!firstVisit) setIsNew(true);
    try {
      localStorage.setItem(SEEN_KEY, JSON.stringify([...list, itemKey].slice(-MAX_SEEN)));
    } catch {
      // Storage full or blocked: no dots, nothing else breaks.
    }
  }, [itemKey]);
  if (!isNew) return null;
  return (
    <span className="pointer-events-none absolute top-2 left-2 rounded-full bg-accent px-1.5 py-0.5 text-[10px] font-bold tracking-wide text-accent-ink uppercase shadow">
      New
    </span>
  );
}
