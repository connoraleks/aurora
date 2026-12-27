"use client";

import { useOptimistic, useState, useTransition } from "react";
import { saveProfileBookcaseAction } from "@/app/(app)/profile-bookcase-actions";
import { BookcaseLookLink } from "@/components/library-view-panel";
import { ErrorText } from "@/components/ui/error-text";
import { Check, Chevron, SwitchKnob } from "@/components/ui/menu-icons";
import { menuHeading, menuItem } from "@/components/ui/menu";
import { Popover } from "@/components/ui/popover";
import { ARRANGE_LABELS, ARRANGEMENTS } from "@/domain/arrangement";
import { changeProfileBookcase, togglePin, type ProfileBookcase } from "@/domain/profile-bookcase";
import { cn } from "@/lib/cn";

/**
 * "How others see your bookcase", on your own profile: how its bookcase is arranged for
 * everyone who can see it, whether it shows when you read each book, and the groups pinned
 * to the top. Each change saves at once and the bookcase below redraws as others see it.
 * Matches the iPhone profile's sheet of the same name.
 */
export function ProfileArrangeMenu({
  bookcase,
  choices,
}: {
  bookcase: ProfileBookcase;
  /** The groups of the current arrangement that can be pinned, pinned ones first. */
  choices: { key: string; title: string; pinned: boolean }[];
}) {
  const [pending, start] = useTransition();
  const [shown, setShown] = useOptimistic(bookcase);
  const [error, setError] = useState<string | null>(null);

  function save(next: ProfileBookcase) {
    setError(null);
    start(async () => {
      setShown(next);
      const result = await saveProfileBookcaseAction(next);
      if (result.error) setError(result.error);
    });
  }

  function pin(key: string, on: boolean) {
    const result = togglePin(
      shown.pinned,
      key,
      on,
      choices.map((c) => c.key),
    );
    if ("error" in result) setError(result.error);
    else save({ ...shown, pinned: result.pinned });
  }

  const pinnedNow = new Set(shown.pinned);
  return (
    <Popover
      align="left"
      closeOnSubmit={false}
      panelClassName="w-[300px]"
      buttonClassName={cn(
        "glass inline-flex h-9 items-center gap-1.5 whitespace-nowrap rounded-full border border-line px-3.5 text-sm font-medium text-ink transition-colors hover:border-line-strong",
        pending && "opacity-70",
      )}
      label={
        <>
          {/* Fewer words on a phone, where the shelf's name stands beside it. */}
          <span className="text-ink-faint sm:hidden">Others see</span>
          <span className="hidden text-ink-faint sm:inline">How others see it</span>
          {ARRANGE_LABELS[shown.arrange]}
          {shown.stackSeries && <span className="hidden text-ink-faint sm:inline">· stacked</span>}
          <Chevron />
        </>
      }
    >
      <p className="px-3 pt-2 text-sm font-semibold text-ink">How others see your bookcase</p>
      <p className="px-3 pb-1 text-xs text-ink-muted">Your own Library keeps its own arrangement.</p>
      {/* Near the top: the long menu scrolls, and the look is what people notice first. */}
      <div className="mt-1 border-t border-line pt-1">
        <BookcaseLookLink />
      </div>
      <div role="group" aria-label="Group by" className="border-t border-line pt-1">
        <p className={menuHeading}>Group by</p>
        {ARRANGEMENTS.map((by) => {
          // The year shelves are the dates.
          const off = by === "year" && !shown.showDates;
          return (
            <button
              key={by}
              type="button"
              role="menuitemradio"
              aria-checked={shown.arrange === by}
              disabled={off}
              onClick={() => save(changeProfileBookcase(shown, { arrange: by }))}
              className={cn(menuItem, off && "cursor-not-allowed opacity-50 hover:bg-transparent")}
            >
              <span className="flex flex-col">
                <span>{ARRANGE_LABELS[by]}</span>
                {off && <span className="text-xs text-ink-faint">Needs your reading dates shown</span>}
              </span>
              {shown.arrange === by && <Check />}
            </button>
          );
        })}
      </div>
      <div className="mt-1 border-t border-line pt-1">
        <button
          type="button"
          role="switch"
          aria-checked={shown.stackSeries}
          onClick={() => save(changeProfileBookcase(shown, { stackSeries: !shown.stackSeries }))}
          className={menuItem}
        >
          <span className="flex flex-col">
            <span>Stack series</span>
            <span className="text-xs text-ink-faint">Each series shows as one stack</span>
          </span>
          <SwitchKnob on={shown.stackSeries} />
        </button>
        <button
          type="button"
          role="switch"
          aria-checked={shown.showDates}
          onClick={() => save(changeProfileBookcase(shown, { showDates: !shown.showDates }))}
          className={menuItem}
        >
          <span className="flex flex-col">
            <span>Show when I read each book</span>
            <span className="text-xs text-ink-faint">
              {shown.showDates ? "Your profile shows the years and dates" : "No years or dates on your profile's bookcase"}
            </span>
          </span>
          <SwitchKnob on={shown.showDates} />
        </button>
      </div>
      <div role="group" aria-label="Pinned first" className="mt-1 border-t border-line pt-1">
        <p className={menuHeading}>Pinned first</p>
        {choices.length === 0 ? (
          <p className="px-3 pb-2 text-sm text-ink-muted">
            Group by series, author or your shelves to pin your favorite groups to the top.
          </p>
        ) : (
          choices.map((c) => {
            const on = pinnedNow.has(c.key);
            return (
              <button key={c.key} type="button" role="menuitemcheckbox" aria-checked={on} onClick={() => pin(c.key, !on)} className={menuItem}>
                <span className="truncate">{c.title}</span>
                <span className={cn("shrink-0 text-xs font-medium", on ? "font-semibold text-accent" : "text-ink-faint")}>{on ? "Pinned" : "Pin"}</span>
              </button>
            );
          })
        )}
      </div>
      {error && <ErrorText className="px-3 py-2">{error}</ErrorText>}
    </Popover>
  );
}
