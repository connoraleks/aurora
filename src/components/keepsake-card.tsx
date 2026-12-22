"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useOptimistic, useRef, useState, useTransition } from "react";
import { moveKeepsakeAction, setKeepsakeAction } from "@/app/(app)/keepsake-actions";
import { KEEPSAKE_INFO, keepsakeGoal, keepsakeStampName, type Keepsake, type ShelfStyle } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";
import { useKeepsakeDrag } from "./keepsake-dnd";
import { KeepsakeMark, ShelfSample } from "./shelf-look";
import { Button } from "./ui/button";
import { useDialogFocus } from "./ui/use-dialog-focus";

/** A shelf (bookcase section) a keepsake can stand on. */
export interface KeepsakeShelf {
  key: string;
  title: string;
}

/**
 * A keepsake standing among the books of a cover grid, the size of a small book, or on a
 * shelf of spines. Tap it to see it up close: its name and the stamp it came with. On your
 * own bookcase it can be dragged to another place (keepsake-dnd.tsx), and the same card moves
 * it to another shelf or puts it away. Matches the iPhone app's KeepsakeSheet.
 */
export function KeepsakeButton({
  keepsake,
  shelf,
  standsOn,
  chosen,
  shelves,
  owner,
  spines = false,
}: {
  keepsake: Keepsake;
  /** The board style, for the card's own bit of shelf. */
  shelf: ShelfStyle;
  /** The key of the section it stands in now. */
  standsOn: string;
  /** The section it was moved to, if any (and if that section shows here). */
  chosen: string | null;
  /** The sections of this bookcase it could stand on, in order. */
  shelves: KeepsakeShelf[];
  /** Your own bookcase (your Library or your profile): it can be moved and put away. */
  owner: boolean;
  /** Standing among spines: it fills the width it is given and answers taps the row's whole height. */
  spines?: boolean;
}) {
  const [open, setOpen] = useState(false);
  const opener = useRef<HTMLDivElement>(null);
  const drag = useKeepsakeDrag(keepsake, standsOn);
  const label = `${KEEPSAKE_INFO[keepsake].name}, a keepsake from the ${keepsakeStampName(keepsake)} stamp`;
  const close = () => {
    setOpen(false);
    opener.current?.focus();
  };
  return (
    <>
      {/* Not a <button>: Firefox doesn't start a drag from one. */}
      <div
        ref={opener}
        {...drag.props}
        role="button"
        tabIndex={0}
        aria-haspopup="dialog"
        aria-label={owner ? `${label}. Move or put away` : label}
        onClick={() => setOpen(true)}
        onKeyDown={(e) => {
          if (e.key !== "Enter" && e.key !== " ") return;
          e.preventDefault();
          setOpen(true);
        }}
        className={cn(
          "relative block w-full cursor-pointer overflow-visible rounded-lg transition-[filter,opacity] select-none hover:brightness-110 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus",
          spines ? "h-full" : "shelf-stand aspect-[2/3]",
          drag.faded && "opacity-40",
        )}
      >
        <KeepsakeMark keepsake={keepsake} className={cn("absolute bottom-0", spines ? "inset-x-0 w-full" : "inset-x-[9%] w-[82%]")} />
        {!spines && <span aria-hidden className="shelf-shadow absolute inset-x-[16%] -bottom-1.5 h-3 rounded-full bg-black/35 blur-md" />}
      </div>
      {open && <KeepsakeCard keepsake={keepsake} shelf={shelf} standsOn={standsOn} chosen={chosen} shelves={shelves} owner={owner} onClose={close} />}
    </>
  );
}

function KeepsakeCard({
  keepsake,
  shelf,
  standsOn,
  chosen,
  shelves,
  owner,
  onClose,
}: {
  keepsake: Keepsake;
  shelf: ShelfStyle;
  standsOn: string;
  chosen: string | null;
  shelves: KeepsakeShelf[];
  owner: boolean;
  onClose: () => void;
}) {
  const router = useRouter();
  const dialog = useRef<HTMLDivElement>(null);
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [picked, setPicked] = useOptimistic(chosen);
  useDialogFocus(dialog, true);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && onClose();
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose]);

  const { name } = KEEPSAKE_INFO[keepsake];
  const titleOf = (key: string) => shelves.find((s) => s.key === key)?.title ?? null;

  function move(section: string | null) {
    setError(null);
    start(async () => {
      setPicked(section);
      const result = await moveKeepsakeAction(keepsake, section ? { section } : null);
      if (result.error) return setError(result.error);
      router.refresh();
    });
  }

  function putAway() {
    setError(null);
    start(async () => {
      const result = await setKeepsakeAction(keepsake, false);
      if (result.error) return setError(result.error);
      onClose();
      router.refresh();
    });
  }

  const choices: { key: string | null; title: string; detail?: string }[] = [
    { key: null, title: "Automatic", detail: picked == null ? `Now on ${titleOf(standsOn) ?? "a shelf"}` : "Finds a shelf by itself" },
    ...shelves.map((s) => ({ key: s.key, title: s.title })),
  ];

  return (
    <div
      className="fixed inset-0 z-40 flex items-end justify-center bg-bg/70 backdrop-blur-sm sm:items-center sm:p-6"
      onClick={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <div
        ref={dialog}
        role="dialog"
        aria-modal="true"
        aria-labelledby="keepsake-title"
        tabIndex={-1}
        data-autofocus
        className="glass flex max-h-[92dvh] w-full max-w-md flex-col rounded-t-3xl px-5 pt-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] shadow-[var(--shadow-md)] sm:rounded-3xl sm:px-7 sm:pt-6 sm:pb-6"
      >
        <div className="flex justify-end">
          <button
            type="button"
            onClick={onClose}
            aria-label="Close"
            className="flex size-11 flex-none items-center justify-center rounded-full bg-surface-sunken text-ink hover:bg-surface-raised"
          >
            <svg aria-hidden viewBox="0 0 16 16" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
              <path d="M4 4l8 8M12 4l-8 8" />
            </svg>
          </button>
        </div>
        <div className="-mt-6 flex flex-col items-center gap-1 text-center">
          <ShelfSample shelf={shelf} className="w-44 px-6 pt-2">
            <KeepsakeMark keepsake={keepsake} className="w-24" />
          </ShelfSample>
          <h2 id="keepsake-title" className="mt-3 font-display text-2xl font-semibold text-ink">
            {name}
          </h2>
          <p className="text-sm text-ink">A keepsake from the {keepsakeStampName(keepsake)} stamp</p>
          <p className="text-sm text-ink-muted">Earned by: {keepsakeGoal(keepsake).toLowerCase()}</p>
        </div>

        {owner && (
          <div className="-mx-1 mt-5 flex min-h-0 flex-col gap-2 overflow-y-auto px-1">
            <div role="radiogroup" aria-labelledby="keepsake-shelf" aria-busy={pending}>
              <p id="keepsake-shelf" className="pb-1 text-xs font-medium tracking-[0.08em] text-ink-muted uppercase">
                Stands on
              </p>
              <ul className="flex flex-col divide-y divide-line rounded-2xl border border-line">
                {choices.map((c) => {
                  const on = (picked ?? null) === c.key;
                  return (
                    <li key={c.key ?? "auto"}>
                      <button
                        type="button"
                        role="radio"
                        aria-checked={on}
                        onClick={() => !on && move(c.key)}
                        className={cn("flex min-h-11 w-full items-center justify-between gap-3 px-4 py-2 text-left text-sm transition-colors hover:bg-surface-sunken", on ? "text-ink" : "text-ink-muted")}
                      >
                        <span className="flex min-w-0 flex-col">
                          <span className={cn("truncate", on && "font-medium")}>{c.title}</span>
                          {c.detail && <span className="text-xs text-ink-faint">{c.detail}</span>}
                        </span>
                        {on && (
                          <svg aria-hidden viewBox="0 0 20 20" className="size-4 flex-none" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                            <path d="m4.5 10.5 3.5 3.5 7.5-8" />
                          </svg>
                        )}
                      </button>
                    </li>
                  );
                })}
              </ul>
            </div>
            <p className="text-xs text-ink-faint">It stands on the same shelf in your Library and on your profile, wherever that shelf shows.</p>
          </div>
        )}

        {error && (
          <p role="alert" className="mt-3 text-sm text-danger">
            {error}
          </p>
        )}

        {owner && (
          <div className="mt-5 flex flex-wrap items-center justify-between gap-2">
            <Button variant="secondary" size="sm" onClick={putAway} aria-busy={pending}>
              Put away
            </Button>
            <Link href="/profile/customize#shelf-look" className="tap-target text-sm font-medium text-ink underline-offset-2 hover:underline">
              Shelf style and keepsakes
            </Link>
          </div>
        )}
      </div>
    </div>
  );
}
