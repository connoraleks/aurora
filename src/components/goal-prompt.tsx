"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import { closeGoalPromptAction } from "@/app/(app)/home/actions";
import { setGoalAction } from "@/app/(app)/stats/actions";
import { GoalShelf } from "@/components/goal-shelf";
import { GoalForm } from "@/components/reading-goal";
import { Button } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { CardCloseButton } from "@/components/ui/card-close";
import { ErrorText } from "@/components/ui/error-text";
import { QuietButton } from "@/components/ui/quiet-button";
import { clampGoalBooks, goalNextText, goalPicks, goalRateText, goalStart, goalVersusText } from "@/domain/goal-shelf";
import { goalTargetText, goalUnitName, type GoalChoice } from "@/domain/stats";
import { counted } from "@/domain/words";
import { cn } from "@/lib/cn";

/**
 * Home's "Fill your 2027 shelf" card, in December and January (goalPromptYear says when it `asks`).
 * It stands a book on a shelf for each one in the goal as you pick the number. Once the goal is set it
 * shows that shelf with the spots still to fill, until you leave Home. Closing it puts it away on every
 * device. The iPhone app has the same card (GoalPromptCard), and its words are in goal-shelf.ts.
 */
export function GoalPrompt({
  year,
  startsLater,
  asks,
  goal,
  lastYear,
  finished,
  book,
}: {
  year: number;
  startsLater: boolean;
  /** The year has no goal yet and the card wasn't closed. */
  asks: boolean;
  /** The year's goal, once it has one. */
  goal: GoalChoice | null;
  /** Books finished the year before. */
  lastYear: number | null;
  /** Books finished in the goal's year so far. */
  finished: number;
  /** The book being read, if it counts toward the goal. */
  book: { title: string; percent: number } | null;
}) {
  const [hidden, setHidden] = useState(false);
  // The goal was set here, so the card stays to show it.
  const [answered, setAnswered] = useState(false);
  const [changing, setChanging] = useState(false);
  const [otherUnit, setOtherUnit] = useState(false);
  const card = useRef<HTMLDivElement>(null);
  const [, startTransition] = useTransition();
  const set = answered && goal?.unit === "books" ? goal.target : null;
  const picking = set === null || changing;
  // The button that sets the goal is at the card's foot, and the card gets shorter: back up to its title.
  useEffect(() => {
    if (!picking) card.current?.scrollIntoView({ block: "nearest" });
  }, [picking]);
  if (hidden || (!asks && set === null)) return null;

  function close() {
    setHidden(true);
    if (asks) startTransition(() => void closeGoalPromptAction(year));
  }

  const title = !picking
    ? `${goalTargetText({ unit: "books", target: set })} in ${year}`
    : otherUnit
      ? `Set your ${year} reading goal`
      : `Fill your ${year} shelf`;
  return (
    <Card ref={card} className="scroll-mt-24 scroll-mb-24 overflow-hidden">
      <CardHeader>
        <CardTitle>{title}</CardTitle>
        <CardCloseButton label="Hide reading goal card" onClick={close} />
      </CardHeader>
      {picking ? (
        <PickGoal
          year={year}
          startsLater={startsLater}
          lastYear={lastYear}
          start={set ?? goalStart(lastYear)}
          otherUnit={otherUnit}
          setOtherUnit={setOtherUnit}
          onSaved={() => {
            setAnswered(true);
            setChanging(false);
            setOtherUnit(false);
          }}
        />
      ) : (
        <>
          <GoalShelf
            books={set}
            filled={{ finished, percent: startsLater ? null : (book?.percent ?? null) }}
            label={`A shelf with ${counted(set, "spot")} to fill`}
          />
          <CardBody className="flex flex-col gap-2 pt-4">
            <p className="text-ink">{goalNextText({ books: set, finished, book, startsLater })}</p>
            <div className="flex items-baseline justify-between gap-4">
              <p className="text-sm text-ink-muted">{goalRateText(set)}</p>
              <QuietButton onClick={() => setChanging(true)}>Change</QuietButton>
            </div>
          </CardBody>
        </>
      )}
    </Card>
  );
}

function PickGoal({
  year,
  startsLater,
  lastYear,
  start,
  otherUnit,
  setOtherUnit,
  onSaved,
}: {
  year: number;
  startsLater: boolean;
  lastYear: number | null;
  start: number;
  /** The goal is being set in pages or hours instead. */
  otherUnit: boolean;
  setOtherUnit: (other: boolean) => void;
  onSaved: () => void;
}) {
  const [books, setBooks] = useState(start);
  const [error, setError] = useState<string>();
  const [saving, startSaving] = useTransition();
  const versus = goalVersusText(books, year, lastYear, startsLater);

  function save() {
    setError(undefined);
    startSaving(async () => {
      const form = new FormData();
      form.set("year", String(year));
      form.set("unit", "books");
      form.set("target", String(books));
      const result = await setGoalAction({}, form).catch(() => ({ ok: false, error: "Couldn't save your goal. Try again." }));
      if (result.ok) onSaved();
      else setError(result.error);
    });
  }

  if (otherUnit) {
    return (
      <CardBody className="flex animate-settle-in flex-col gap-4 pt-2">
        <GoalForm year={year} current={null} startUnit="pages" onDone={onSaved} />
        {startsLater && <p className="text-sm text-ink-muted">It starts January 1.</p>}
        <QuietButton onClick={() => setOtherUnit(false)}>Count books instead</QuietButton>
      </CardBody>
    );
  }

  return (
    <>
      <GoalShelf books={books} label={`A shelf with ${counted(books, "book")}`} />
      <CardBody className="flex flex-col gap-4 pt-4">
        <div className="flex items-center justify-between gap-3">
          <div className="min-w-0" aria-live="polite">
            <p className="flex items-baseline gap-2 text-ink">
              <span className="font-display text-5xl leading-none font-semibold tabular-nums">{books}</span>
              <span className="text-lg font-medium">{goalUnitName("books", books)}</span>
            </p>
            <p className="mt-1.5 text-sm text-ink-muted">
              {goalRateText(books)}
              {versus && <span className="block">{versus}</span>}
            </p>
          </div>
          <div className="flex shrink-0 gap-2">
            <StepButton label="One book fewer" disabled={books <= 1} step={() => setBooks((n) => clampGoalBooks(n - 1))}>
              −
            </StepButton>
            <StepButton label="One book more" disabled={clampGoalBooks(books + 1) === books} step={() => setBooks((n) => clampGoalBooks(n + 1))}>
              +
            </StepButton>
          </div>
        </div>
        <div className="grid auto-cols-fr grid-cols-2 gap-2 min-[360px]:grid-flow-col min-[360px]:grid-cols-none">
          {goalPicks(year, lastYear).map((pick) => (
            <button
              key={pick.says}
              type="button"
              aria-pressed={pick.books === books}
              onClick={() => setBooks(pick.books)}
              className={cn(
                "flex min-h-14 flex-col items-center justify-center rounded-2xl border px-1 py-1.5 text-ink transition-colors",
                pick.books === books ? "border-accent bg-accent-soft" : "border-field-edge hover:bg-surface-sunken",
              )}
            >
              <span className="font-semibold tabular-nums">{pick.books}</span>
              <span className="text-xs">{pick.says}</span>
            </button>
          ))}
        </div>
        {startsLater && <p className="text-sm text-ink-muted">It starts January 1.</p>}
        <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
          <Button onClick={save} disabled={saving} aria-busy={saving}>
            {saving ? "Saving…" : "Set my goal"}
          </Button>
          <QuietButton className="self-center" onClick={() => setOtherUnit(true)}>
            Pages or hours
          </QuietButton>
        </div>
        {error && <ErrorText>{error}</ErrorText>}
      </CardBody>
    </>
  );
}

/** A round − or +, which keeps going while it's held down. */
function StepButton({ label, disabled, step, children }: { label: string; disabled: boolean; step: () => void; children: React.ReactNode }) {
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const held = useRef(false);
  const stop = () => clearTimeout(timer.current);
  useEffect(() => stop, []);
  // Once it can't go further the button is disabled and never hears the finger lift.
  useEffect(() => {
    if (disabled) stop();
  }, [disabled]);

  function hold() {
    held.current = false;
    const again = (wait: number) => {
      timer.current = setTimeout(() => {
        held.current = true;
        step();
        again(90);
      }, wait);
    };
    stop();
    again(450);
  }

  return (
    <button
      type="button"
      aria-label={label}
      disabled={disabled}
      onPointerDown={(e) => e.button === 0 && hold()}
      onPointerUp={stop}
      onPointerLeave={stop}
      onPointerCancel={stop}
      onContextMenu={(e) => e.preventDefault()}
      // The click that ends a hold doesn't count once more.
      onClick={() => {
        if (!held.current) step();
        held.current = false;
      }}
      className="grid size-11 touch-manipulation place-items-center rounded-full border border-field-edge text-2xl leading-none font-medium text-ink transition-colors select-none hover:bg-surface-sunken disabled:opacity-(--faded)"
    >
      <span aria-hidden>{children}</span>
    </button>
  );
}
