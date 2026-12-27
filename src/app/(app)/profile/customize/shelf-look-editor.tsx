"use client";

import { useState } from "react";
import { KeepsakeMark, ShelfSample, ThinName } from "@/components/shelf-look";
import { Stars } from "@/components/star-rating";
import { bookShelfLabel } from "@/domain/shelf-label";
import {
  KEEPSAKES,
  KEEPSAKE_INFO,
  MAX_KEEPSAKES,
  SHELF_BACKS,
  SHELF_BACK_LABELS,
  SHELF_EDGES,
  SHELF_EDGE_LABELS,
  SHELF_LABELS,
  SHELF_STYLES,
  keepsakeGoal,
  keepsakeStampName,
  toggleKeepsake,
  type Keepsake,
  type ShelfLook,
} from "@/domain/shelf-look";
import { cn } from "@/lib/cn";
import { Section } from "./editor-parts";

const HINT =
  "The boards your books stand on, their front edge, what's behind them, and small keepsakes set out among them. They show on your profile and in your own Library. Each keepsake comes with a stamp.";

/** Three book spines, to show a board with something on it. */
export function Spines() {
  return (
    <>
      <span aria-hidden className="h-9 w-2.5 rounded-[2px] bg-ink-muted" />
      <span aria-hidden className="h-11 w-3 rounded-[2px] bg-accent" />
      <span aria-hidden className="h-8 w-2.5 rounded-[2px] bg-ink-faint" />
    </>
  );
}

/** Which boards your books stand on. */
export function ShelfStylePicker({ value, onChange }: { value: ShelfLook; onChange: (next: ShelfLook) => void }) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">Shelf style</legend>
      <div className="grid grid-cols-3 gap-2 sm:grid-cols-5">
        {SHELF_STYLES.map((shelf) => (
          <button
            key={shelf}
            type="button"
            aria-pressed={value.shelf === shelf}
            onClick={() => onChange({ ...value, shelf })}
            className={cn(
              "flex min-h-11 flex-col items-center gap-2 rounded-xl border px-2 pb-2 pt-3 text-xs transition-colors",
              value.shelf === shelf ? "border-ink bg-surface text-ink" : "border-line text-ink-muted hover:border-line-strong",
            )}
          >
            <ShelfSample shelf={shelf} className="w-full px-2">
              <Spines />
            </ShelfSample>
            {SHELF_LABELS[shelf]}
          </button>
        ))}
      </div>
    </fieldset>
  );
}

/** What's behind the shelves: only offered with a shelf style, since a back needs a board to end on. */
export function ShelfBackPicker({ value, onChange }: { value: ShelfLook; onChange: (next: ShelfLook) => void }) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">Shelf back</legend>
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
        {SHELF_BACKS.map((back) => (
          <button
            key={back}
            type="button"
            aria-pressed={value.back === back}
            onClick={() => onChange({ ...value, back })}
            className={cn(
              "flex min-h-11 flex-col items-center gap-2 rounded-xl border px-2 pb-2 pt-2 text-xs transition-colors",
              value.back === back ? "border-ink bg-surface text-ink" : "border-line text-ink-muted hover:border-line-strong",
            )}
          >
            <ShelfSample shelf={value.shelf} back={back} className="w-full px-2 pt-2">
              <Spines />
              <KeepsakeMark keepsake="hourglass" className="w-9" />
            </ShelfSample>
            {SHELF_BACK_LABELS[back]}
          </button>
        ))}
      </div>
      <p className="text-sm text-ink-muted">What&rsquo;s behind your books and keepsakes, so pale ones stand out. Blur follows your background color, and Color your cards.</p>
    </fieldset>
  );
}

const SAMPLE_BOOK = { title: "Dune", status: "finished", percent: 100, rating: 9 };

/** What the big sample shelf's label says when that edge is picked: what goes there, as it stands for every book on it. */
export function sampleShelfLabel(look: ShelfLook) {
  return look.edge === "labels" ? bookShelfLabel({ ...SAMPLE_BOOK, title: "Book title" }) : undefined;
}

/** The front of each shelf: labels set into a tall board, or a thin board with the stars or the name under it. Only offered with a shelf style. */
export function ShelfEdgePicker({ value, onChange }: { value: ShelfLook; onChange: (next: ShelfLook) => void }) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">Shelf edge</legend>
      <div className="grid grid-cols-2 gap-2 min-[360px]:grid-cols-3">
        {SHELF_EDGES.map((edge) => (
          <button
            key={edge}
            type="button"
            aria-pressed={value.edge === edge}
            onClick={() => onChange({ ...value, edge })}
            className={cn(
              "flex min-h-11 flex-col items-center justify-between gap-2 rounded-xl border px-2 pb-2 pt-3 text-xs transition-colors",
              value.edge === edge ? "border-ink bg-surface text-ink" : "border-line text-ink-muted hover:border-line-strong",
            )}
          >
            <span aria-hidden className="flex w-full max-w-36 flex-col gap-2">
              <ShelfSample shelf={value.shelf} label={edge === "labels" ? bookShelfLabel(SAMPLE_BOOK) : undefined} className="w-full px-2">
                <Spines />
              </ShelfSample>
              {edge !== "labels" && (
                <span className="flex h-4 flex-col justify-center px-2 text-start">
                  {edge === "thin" ? <Stars rating={SAMPLE_BOOK.rating} starClassName="size-3" /> : <ThinName title={SAMPLE_BOOK.title} />}
                </span>
              )}
            </span>
            {SHELF_EDGE_LABELS[edge]}
          </button>
        ))}
      </div>
      <p className="text-sm text-ink-muted">Labels put each book&rsquo;s title and stars on the shelf. Thin shelves show one thing below every book: its rating, with progress for what you&rsquo;re reading, or its name.</p>
    </fieldset>
  );
}

/** Choose the shelf style and set keepsakes out. `earned` are the keepsakes your stamps came with. */
export function ShelfLookSection({
  value,
  earned,
  backReady = true,
  edgeReady = true,
  onChange,
}: {
  value: ShelfLook;
  earned: readonly Keepsake[];
  /** False until the shelf back can be saved: the choice is left out. */
  backReady?: boolean;
  /** False until the shelf edge can be saved: the choice is left out. */
  edgeReady?: boolean;
  onChange: (next: ShelfLook) => void;
}) {
  // Why the last tap did nothing (a keepsake not earned yet, or six already out).
  const [note, setNote] = useState<string | null>(null);
  const toggle = (keepsake: Keepsake) => {
    const result = toggleKeepsake(value.keepsakes, keepsake, !value.keepsakes.includes(keepsake), earned);
    if ("error" in result) return setNote(result.error);
    setNote(null);
    onChange({ ...value, keepsakes: result.keepsakes });
  };
  return (
    <Section
      id="shelf-look"
      title="Bookcase look"
      value={`${SHELF_LABELS[value.shelf]}${value.keepsakes.length > 0 ? `, ${value.keepsakes.length} ${value.keepsakes.length === 1 ? "keepsake" : "keepsakes"}` : ""}`}
      hint={HINT}
    >
      <ShelfSample shelf={value.shelf} back={value.back} label={sampleShelfLabel(value)} className="min-h-24 self-stretch rounded-2xl border border-line px-6 pt-4">
        <span className="flex items-end gap-1">
          <Spines />
        </span>
        {value.keepsakes.map((k) => (
          <KeepsakeMark key={k} keepsake={k} className="w-12" />
        ))}
      </ShelfSample>

      <ShelfStylePicker value={value} onChange={onChange} />
      {edgeReady && value.shelf !== "none" && <ShelfEdgePicker value={value} onChange={onChange} />}
      {backReady && value.shelf !== "none" && <ShelfBackPicker value={value} onChange={onChange} />}

      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">
          Keepsakes{" "}
          <span className="font-normal text-ink-muted">
            {value.keepsakes.length} of {MAX_KEEPSAKES} set out
          </span>
        </legend>
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-5">
          {KEEPSAKES.map((keepsake) => {
            const has = earned.includes(keepsake);
            const at = value.keepsakes.indexOf(keepsake);
            return (
              <button
                key={keepsake}
                type="button"
                aria-pressed={at >= 0}
                onClick={() => toggle(keepsake)}
                className={cn(
                  "relative flex min-h-11 flex-col items-center gap-1 rounded-xl border px-2 pb-2 pt-1 text-center transition-colors",
                  at >= 0 ? "border-ink bg-surface" : "border-line hover:border-line-strong",
                )}
              >
                <KeepsakeMark keepsake={keepsake} className={cn("w-14", !has && "opacity-35 grayscale")} />
                <span className="text-sm font-medium text-ink">{KEEPSAKE_INFO[keepsake].name}</span>
                <span className="text-xs text-ink-muted">{has ? `${keepsakeStampName(keepsake)} stamp` : `Not yet: ${keepsakeGoal(keepsake).toLowerCase()}`}</span>
                {at >= 0 && (
                  <>
                    <span aria-hidden className="absolute right-1.5 top-1.5 flex size-5 items-center justify-center rounded-full bg-ink text-xs font-semibold text-bg">
                      {at + 1}
                    </span>
                    <span className="sr-only">Number {at + 1} on the shelf</span>
                  </>
                )}
              </button>
            );
          })}
        </div>
        <p className="text-sm text-ink-muted" role="status">
          {note ?? "Tap a keepsake to set it out, and again to put it away. Each finds a shelf of its own at the end of a section; tap one on your bookcase to see it up close or move it to another shelf."}
        </p>
      </fieldset>
    </Section>
  );
}
