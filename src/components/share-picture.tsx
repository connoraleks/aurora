"use client";

import { useEffect, useState, type ReactNode } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import type { QuoteCardShape, QuoteCardTheme } from "@/domain/quote-card";
import { cn } from "@/lib/cn";

/**
 * A picture to share, drawn by the website: a quote (POST /api/v1/quote-card) or a reading
 * moment (POST /api/v1/share-card). The reader picks square or tall and Night or Paper; this
 * shows the picture and hands it to the share sheet, or saves it where sharing files isn't
 * offered (most desktop browsers).
 */

const SHAPES: { value: QuoteCardShape; label: string }[] = [
  { value: "square", label: "Square" },
  { value: "tall", label: "Tall (stories)" },
];
const THEMES: { value: QuoteCardTheme; label: string }[] = [
  { value: "night", label: "Night" },
  { value: "paper", label: "Paper" },
];

/** Night or Paper as the app wears it now (System asks the device). Only once the page is up: a panel somebody opened. */
export function appLookNow(): QuoteCardTheme {
  const theme = document.documentElement.dataset.theme;
  return theme === "paper" || (theme === "system" && window.matchMedia("(prefers-color-scheme: light)").matches) ? "paper" : "night";
}

export interface SharePictureRequest {
  endpoint: "/api/v1/quote-card" | "/api/v1/share-card";
  /** Everything but the shape and look, which the panel adds. */
  payload: Record<string, unknown>;
  fileName: string;
  /** Read out for the picture. */
  alt: string;
  /** Why a shape can't be drawn, known before asking (a quote too long for a square). */
  problem?: (shape: QuoteCardShape) => string | null;
  /**
   * A page on this site sent along with the picture ("/books/…", or "/" for the home page), so
   * chats show a link people can tap: text inside a picture can't be tapped anywhere.
   */
  linkPath?: string;
  /** Says that the link goes along, where the picture can be shared from here (not only saved). */
  linkNote?: string;
  /**
   * A sticker: one shape cut out of its background, to go over the reader's own photo. It
   * starts on Paper, shows on a plain backing, and can be copied to paste into a story.
   */
  cutOut?: boolean;
}

/** One of a picture's choices, as a pill: its shape, its look, a side of the library card. */
export const pictureChoice = (on: boolean) =>
  cn("h-8 rounded-full border px-3 text-sm font-medium", on ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:text-ink");

/** Whether the picture says who it is about. */
export function NameSwitch({ label, on, onChange }: { label: string; on: boolean; onChange: (on: boolean) => void }) {
  return (
    <label className="flex min-h-11 items-center gap-3 text-sm text-ink">
      <input type="checkbox" role="switch" checked={on} onChange={(e) => onChange(e.target.checked)} className="size-5 shrink-0 accent-accent" />
      <span className="min-w-0">{label}</span>
    </label>
  );
}

/**
 * `options`: choices of the picture's own (a switch for what it shows), under the shape and look.
 * `footer`: something else to do from here (send a link instead), under the picture's buttons.
 * `startLook`: the look it opens in, when that isn't Night (or Paper for a cut-out).
 */
export function SharePicturePanel({ request, note, options, footer, startLook, onDone }: { request: SharePictureRequest; note?: ReactNode; options?: ReactNode; footer?: ReactNode; startLook?: QuoteCardTheme; onDone: () => void }) {
  const [shape, setShape] = useState<QuoteCardShape>("square");
  const [theme, setTheme] = useState<QuoteCardTheme>(startLook ?? (request.cutOut ? "paper" : "night"));
  const [card, setCard] = useState<{ key: string; url: string; file: File } | null>(null);
  const [failed, setFailed] = useState<{ key: string; message: string } | null>(null);
  const [copied, setCopied] = useState<string | null>(null);
  const { endpoint, fileName, problem, cutOut = false } = request;
  const payload = JSON.stringify(request.payload);
  const key = `${payload}:${shape}:${theme}`;
  const early = problem?.(shape) ?? null;

  useEffect(() => {
    if (early) return;
    const stop = new AbortController();
    let made: string | null = null;
    (async () => {
      try {
        const res = await fetch(endpoint, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ ...JSON.parse(payload), shape, theme }),
          signal: stop.signal,
        });
        if (!res.ok) {
          const reply = (await res.json().catch(() => null)) as { message?: string } | null;
          setFailed({ key, message: reply?.message ?? "The picture couldn't be drawn. Try again." });
          return;
        }
        const blob = await res.blob();
        made = URL.createObjectURL(blob);
        setCard({ key, url: made, file: new File([blob], fileName, { type: "image/png" }) });
      } catch {
        if (!stop.signal.aborted) setFailed({ key, message: "The picture couldn't be drawn. Check your connection and try again." });
      }
    })();
    return () => {
      stop.abort();
      if (made) URL.revokeObjectURL(made);
    };
  }, [endpoint, payload, fileName, shape, theme, key, early]);

  const ready = card?.key === key ? card : null;
  const error = early ?? (failed?.key === key ? failed.message : null);
  const canShareFile = ready != null && typeof navigator !== "undefined" && !!navigator.canShare?.({ files: [ready.file] });

  async function share() {
    if (!ready) return;
    const url = request.linkPath ? new URL(request.linkPath, window.location.origin).toString() : undefined;
    // Where an app can't take a picture and a link together, the picture alone.
    const withLink = url && navigator.canShare?.({ files: [ready.file], url }) ? { files: [ready.file], url } : { files: [ready.file] };
    try {
      await navigator.share(withLink);
    } catch {
      // Cancelled: nothing to do.
    }
  }

  // Not every browser can put a picture on the clipboard; those that can't still save or share it.
  const canCopy = cutOut && ready != null && typeof ClipboardItem !== "undefined" && !!navigator.clipboard?.write;
  async function copy() {
    if (!ready) return;
    try {
      await navigator.clipboard.write([new ClipboardItem({ "image/png": ready.file })]);
      setCopied(key);
    } catch {
      setFailed({ key, message: "The picture couldn't be copied. Save it instead." });
    }
  }

  return (
    <div className="flex flex-col gap-3 rounded-xl border border-line p-3">
      <div className="flex flex-wrap gap-2" role="group" aria-label={cutOut ? "Picture look" : "Picture shape and look"}>
        {!cutOut && (
          <>
            {SHAPES.map((s) => (
              <button key={s.value} type="button" aria-pressed={shape === s.value} onClick={() => setShape(s.value)} className={pictureChoice(shape === s.value)}>
                {s.label}
              </button>
            ))}
            <span className="w-px self-stretch bg-line" aria-hidden />
          </>
        )}
        {THEMES.map((t) => (
          <button key={t.value} type="button" aria-pressed={theme === t.value} onClick={() => setTheme(t.value)} className={pictureChoice(theme === t.value)}>
            {t.label}
          </button>
        ))}
      </div>
      {options}
      {error ? (
        <Alert tone="danger">{error}</Alert>
      ) : (
        <div
          className={cn(
            "w-full max-w-64 overflow-hidden rounded-xl border border-line",
            cutOut ? "aspect-[3/5] max-w-52 bg-accent-soft p-3" : shape === "tall" ? "aspect-[9/16] max-w-44 bg-surface-sunken" : "aspect-square bg-surface-sunken",
          )}
          aria-busy={!ready}
        >
          {ready && (
            // eslint-disable-next-line @next/next/no-img-element -- a picture made on request, held in memory
            <img src={ready.url} alt={request.alt} className={cn("size-full", cutOut ? "object-contain" : "object-cover")} />
          )}
        </div>
      )}
      {note && <p className="text-xs text-ink-faint">{note}</p>}
      {canShareFile && request.linkNote && <p className="text-xs text-ink-faint">{request.linkNote}</p>}
      <div className="flex flex-wrap gap-2">
        {canCopy && (
          <Button size="sm" onClick={copy} aria-live="polite">
            {copied === key ? "Copied" : "Copy"}
          </Button>
        )}
        {canShareFile && (
          <Button size="sm" variant={canCopy ? "secondary" : "primary"} onClick={share}>
            Share
          </Button>
        )}
        {ready && (
          <a
            href={ready.url}
            download={ready.file.name}
            className={cn(
              "inline-flex h-8 items-center rounded-full px-3.5 text-sm font-semibold",
              canShareFile || canCopy ? "text-ink-muted hover:bg-surface-sunken hover:text-ink" : "bg-primary text-primary-ink",
            )}
          >
            Save picture
          </a>
        )}
        <Button size="sm" variant="ghost" onClick={onDone}>
          Done
        </Button>
      </div>
      {footer}
    </div>
  );
}

/**
 * A "Share as picture" button that opens the panel in place, under whatever it sits in. `icon`:
 * just the share mark, for a card's corner; the button stays there and `className` places the
 * panel, which is a sibling of it.
 */
export function SharePictureButton({
  request,
  label = "Share as picture",
  note,
  variant = "secondary",
  icon = false,
  className,
}: {
  request: SharePictureRequest;
  label?: string;
  note?: ReactNode;
  variant?: "primary" | "secondary" | "ghost";
  icon?: boolean;
  className?: string;
}) {
  const [open, setOpen] = useState(false);
  if (icon)
    return (
      <>
        <Button size="sm" variant="ghost" edge="end" title={label} aria-label={label} aria-expanded={open} onClick={() => setOpen((o) => !o)}>
          <svg aria-hidden viewBox="0 0 24 24" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <path d="M12 14.5V3.5M8 7l4-3.8L16 7M7.5 10.5H6.7A1.7 1.7 0 0 0 5 12.2v6.6a1.7 1.7 0 0 0 1.7 1.7h10.6a1.7 1.7 0 0 0 1.7-1.7v-6.6a1.7 1.7 0 0 0-1.7-1.7h-.8" />
          </svg>
        </Button>
        {open && (
          <div className={className}>
            <SharePicturePanel request={request} note={note} onDone={() => setOpen(false)} />
          </div>
        )}
      </>
    );
  return (
    // Open, it takes the whole line where buttons sit side by side.
    <div className={cn("flex flex-col gap-3", open && "w-full", className)}>
      {!open && (
        <div>
          <Button size="sm" variant={variant} edge={variant === "ghost" ? "start" : undefined} onClick={() => setOpen(true)} aria-expanded={false}>
            {label}
          </Button>
        </div>
      )}
      {open && <SharePicturePanel request={request} note={note} onDone={() => setOpen(false)} />}
    </div>
  );
}
