"use client";

import Link from "next/link";
import { useMemo, useState, useTransition } from "react";
import { BookCover } from "@/components/ui/book-cover";
import { Alert } from "@/components/ui/alert";
import { Button, ButtonLink, buttonClasses } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { themeClasses } from "@/components/profile-space";
import {
  ACCENTS,
  ACCENT_LABELS,
  BACKDROPS,
  BACKDROP_LABELS,
  FONT_LABELS,
  HEADING_FONTS,
  STATUS_MAX,
  THEME_NOTE_MAX,
  TOP_BOOKS_MAX,
  moveBook,
  statusUntil,
  type PageTheme,
  type SpaceBook,
} from "@/domain/profile-space";
import { cn } from "@/lib/cn";
import type { MyPage } from "@/lib/profile-space";
import { savePageAction } from "./actions";

function Section({ id, title, hint, children }: { id: string; title: string; hint: string; children: React.ReactNode }) {
  return (
    <section id={id} aria-labelledby={`${id}-title`} className="glass flex scroll-mt-24 flex-col gap-4 rounded-[28px] p-5 sm:p-6">
      <div className="flex flex-col gap-1">
        <h2 id={`${id}-title`} className="font-display text-xl font-semibold tracking-tight text-ink">
          {title}
        </h2>
        <p className="text-sm text-ink-muted">{hint}</p>
      </div>
      {children}
    </section>
  );
}

function Choice({ selected, onClick, children }: { selected: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={selected}
      onClick={onClick}
      className={cn(
        "flex min-h-11 flex-col items-center gap-1.5 rounded-xl border p-2 text-xs transition-colors",
        selected ? "border-ink text-ink" : "border-line text-ink-muted hover:text-ink",
      )}
    >
      {children}
    </button>
  );
}

/** Books from your library, filtered as you type, to add to the Top 8 or pick as theme book. */
function LibraryPicker({ library, exclude, onPick, label }: { library: SpaceBook[]; exclude: Set<string>; onPick: (b: SpaceBook) => void; label: string }) {
  const [q, setQ] = useState("");
  const shown = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return library
      .filter((b) => !exclude.has(b.id))
      .filter((b) => !needle || b.title.toLowerCase().includes(needle) || b.authors.some((a) => a.toLowerCase().includes(needle)))
      .slice(0, 12);
  }, [library, exclude, q]);
  if (library.length === 0) {
    return (
      <p className="text-sm text-ink-muted">
        Books you add to your <Link href="/shelf" className="font-medium text-ink underline-offset-2 hover:underline">Library</Link> show up here to pick from.
      </p>
    );
  }
  return (
    <div className="flex flex-col gap-2">
      <Input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Search your library" aria-label={label} />
      <ul className="flex flex-col gap-1">
        {shown.map((b) => (
          <li key={b.id}>
            <button type="button" onClick={() => onPick(b)} className="flex min-h-11 w-full items-center gap-3 rounded-xl px-2 py-1.5 text-left hover:bg-surface-sunken">
              <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-8" />
              <span className="min-w-0 flex-1">
                <span className="block truncate text-sm font-medium text-ink">{b.title}</span>
                {b.authors.length > 0 && <span className="block truncate text-xs text-ink-muted">{b.authors.join(", ")}</span>}
              </span>
              <span className="text-sm font-medium text-ink">Add</span>
            </button>
          </li>
        ))}
        {shown.length === 0 && <li className="px-2 text-sm text-ink-muted">No matches in your library.</li>}
      </ul>
    </div>
  );
}

export function PageEditor({ page, username }: { page: MyPage; username: string }) {
  const [status, setStatus] = useState(page.status.text);
  const [pinned, setPinned] = useState(page.status.pinned);
  const [theme, setTheme] = useState<PageTheme>(page.theme);
  const [top, setTop] = useState<SpaceBook[]>(page.topBooks);
  const [themeBook, setThemeBook] = useState<SpaceBook | null>(
    page.themeBookId ? (page.library.find((b) => b.id === page.themeBookId) ?? null) : null,
  );
  const [note, setNote] = useState(page.themeNote);
  const [pending, start] = useTransition();
  const [result, setResult] = useState<{ error?: string; saved?: number }>({});
  // What a "Book cover" backdrop glows with: the theme book, else the first Top 8 book.
  const coverBook = themeBook ?? top[0] ?? null;
  const statusChanged = status.trim() !== page.status.text;

  function save() {
    start(async () => {
      setResult(
        await savePageAction({
          status,
          pinned,
          backdrop: theme.backdrop,
          accent: theme.accent,
          font: theme.font,
          themeBookId: themeBook?.id ?? "",
          themeNote: note,
          topBooks: top.map((b) => b.id),
        }),
      );
    });
  }

  return (
    <div className="flex flex-col gap-6">
      <Section id="status" title="Status line" hint="A line under your name, like an away message. It disappears after 7 days unless you pin it.">
        <Input
          value={status}
          maxLength={STATUS_MAX}
          onChange={(e) => setStatus(e.target.value)}
          placeholder="Ch. 32 of Wind and Truth, do not talk to me"
          aria-label="Status line"
        />
        <div className="flex flex-wrap items-center justify-between gap-3 text-sm">
          <label className="flex min-h-11 items-center gap-2 text-ink">
            <input type="checkbox" checked={pinned} onChange={(e) => setPinned(e.target.checked)} className="size-4" />
            Pin it so it stays
          </label>
          <span className="text-ink-faint">
            {status.trim() ? (pinned ? "Stays until you change it" : statusUntil(statusChanged ? null : page.status.setAt)) : ""}{" "}
            <span className="tabular-nums">
              {status.length}/{STATUS_MAX}
            </span>
          </span>
        </div>
      </Section>

      <Section id="theme" title="Theme" hint="The backdrop behind your whole page, a color for its buttons, links and little touches, and the font for every heading.">
        <div className={cn("relative isolate overflow-hidden rounded-2xl border border-line p-5", themeClasses(theme))}>
          {theme.backdrop === "cover" && coverBook?.cover_url ? (
            // eslint-disable-next-line @next/next/no-img-element -- a blurred wash of a catalog cover, like CoverBackdrop
            <img src={coverBook.cover_url} alt="" aria-hidden className="absolute inset-0 -z-10 size-full scale-125 object-cover opacity-60 blur-2xl saturate-150" />
          ) : (
            <div aria-hidden className="bg-page-backdrop absolute inset-0 -z-10" style={{ opacity: "var(--backdrop-opacity)" }} />
          )}
          <p className="font-page text-2xl font-semibold text-ink">How your page looks</p>
          <p className="flex items-center gap-2 pt-1 text-sm italic text-ink">
            <span aria-hidden className="bg-page-accent size-2.5 rounded-full" />
            {status.trim() || "Your status line"}
          </p>
          <div className="flex flex-wrap items-center gap-3 pt-3">
            <span className={buttonClasses({ size: "sm" })}>A button</span>
            <span className="text-sm font-medium text-accent underline underline-offset-2">A link</span>
          </div>
        </div>
        {theme.backdrop === "cover" && (
          <p className="text-sm text-ink-muted">
            {coverBook
              ? `Your page glows with the colors of ${coverBook.title}.`
              : "Pick a theme book or a Top 8 book below and your page glows with its cover."}
          </p>
        )}
        <fieldset className="flex flex-col gap-2">
          <legend className="pb-2 text-sm font-medium text-ink">Backdrop</legend>
          <div className="grid grid-cols-3 gap-2 sm:grid-cols-7">
            {BACKDROPS.map((b) => (
              <Choice key={b} selected={theme.backdrop === b} onClick={() => setTheme({ ...theme, backdrop: b })}>
                <span aria-hidden className={cn("bg-page-backdrop h-8 w-full rounded-lg", `page-backdrop-${b}`)} />
                {BACKDROP_LABELS[b]}
              </Choice>
            ))}
          </div>
        </fieldset>
        <fieldset className="flex flex-col gap-2">
          <legend className="pb-2 text-sm font-medium text-ink">Accent</legend>
          <div className="grid grid-cols-3 gap-2 sm:grid-cols-6">
            {ACCENTS.map((a) => (
              <Choice key={a} selected={theme.accent === a} onClick={() => setTheme({ ...theme, accent: a })}>
                <span aria-hidden className={cn("bg-page-accent size-6 rounded-full", `page-accent-${a}`)} />
                {ACCENT_LABELS[a]}
              </Choice>
            ))}
          </div>
        </fieldset>
        <fieldset className="flex flex-col gap-2">
          <legend className="pb-2 text-sm font-medium text-ink">Heading font</legend>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
            {HEADING_FONTS.map((f) => (
              <Choice key={f} selected={theme.font === f} onClick={() => setTheme({ ...theme, font: f })}>
                <span aria-hidden className={cn("font-page text-lg text-ink", `page-font-${f}`)}>
                  Aa
                </span>
                {FONT_LABELS[f]}
              </Choice>
            ))}
          </div>
        </fieldset>
      </Section>

      <Section id="theme-book" title="Theme book" hint="One book that sums you up, shown big near the top of your page, with a line about it.">
        {themeBook ? (
          <div className="flex items-start gap-4">
            <BookCover title={themeBook.title} authors={themeBook.authors} src={themeBook.cover_url} className="w-20" />
            <div className="flex min-w-0 flex-1 flex-col gap-2">
              <p className="font-medium text-ink">{themeBook.title}</p>
              <Input
                value={note}
                maxLength={THEME_NOTE_MAX}
                onChange={(e) => setNote(e.target.value)}
                placeholder="I reread it every winter"
                aria-label="A line about your theme book"
              />
              <div>
                <Button type="button" size="sm" variant="ghost" onClick={() => setThemeBook(null)}>
                  Remove
                </Button>
              </div>
            </div>
          </div>
        ) : (
          <LibraryPicker library={page.library} exclude={new Set()} onPick={setThemeBook} label="Search your library for a theme book" />
        )}
      </Section>

      <Section id="top8" title="Top 8" hint={`Up to ${TOP_BOOKS_MAX} all-time favorites, in your order. Friends who can see your library see them.`}>
        {top.length > 0 && (
          <ol className="flex flex-col gap-2">
            {top.map((b, i) => (
              <li key={b.id} className="flex items-center gap-3">
                <span className="w-5 text-right text-sm font-semibold text-ink-muted tabular-nums">{i + 1}</span>
                <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-8" />
                <span className="min-w-0 flex-1 truncate text-sm text-ink">{b.title}</span>
                <Button type="button" size="sm" variant="ghost" disabled={i === 0} onClick={() => setTop(moveBook(top, i, i - 1))} aria-label={`Move ${b.title} up`}>
                  ↑
                </Button>
                <Button
                  type="button"
                  size="sm"
                  variant="ghost"
                  disabled={i === top.length - 1}
                  onClick={() => setTop(moveBook(top, i, i + 1))}
                  aria-label={`Move ${b.title} down`}
                >
                  ↓
                </Button>
                <Button type="button" size="sm" variant="ghost" onClick={() => setTop(top.filter((x) => x.id !== b.id))} aria-label={`Remove ${b.title}`}>
                  Remove
                </Button>
              </li>
            ))}
          </ol>
        )}
        {top.length < TOP_BOOKS_MAX ? (
          <LibraryPicker library={page.library} exclude={new Set(top.map((b) => b.id))} onPick={(b) => setTop([...top, b])} label="Search your library for your Top 8" />
        ) : (
          <p className="text-sm text-ink-muted">That&apos;s all eight. Remove one to swap it out.</p>
        )}
      </Section>

      {result.error && <Alert tone="danger">{result.error}</Alert>}
      {result.saved && !result.error && <Alert tone="success">Saved. Your page is updated.</Alert>}
      <div className="sticky bottom-4 z-10 flex flex-wrap gap-2">
        <Button type="button" onClick={save} disabled={pending}>
          {pending ? "Saving…" : "Save my page"}
        </Button>
        <ButtonLink href={`/people/${username}`} variant="secondary">
          View my page
        </ButtonLink>
      </div>
    </div>
  );
}
