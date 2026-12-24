"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { useWayBack } from "@/components/back-trail";
import { BookCover } from "@/components/ui/book-cover";
import { Alert } from "@/components/ui/alert";
import { Button, ButtonLink, buttonClasses } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { themeClasses, themeStyle } from "@/components/profile-space";
import {
  DEFAULT_CUSTOM_ACCENT,
  DEFAULT_CUSTOM_BACKDROP,
  DEFAULT_CUSTOM_CARD,
  PRESETS,
  customBackdropCss,
  normalizeHex,
  presetFor,
  resolveAccent,
  washStops,
} from "@/domain/app-theme";
import {
  ACCENTS,
  ACCENT_LABELS,
  BACKDROPS,
  BACKDROP_LABELS,
  CARD_HINTS,
  CARD_LABELS,
  CARD_STYLES,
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
import type { PagePanels, PromptAnswer } from "@/domain/profile-showcase";
import { LABELS, sameLook, type AppLook } from "@/domain/settings";
import { storedCoverSrc } from "@/domain/stored-covers";
import { cn } from "@/lib/cn";
import type { MyPage } from "@/lib/profile-space";
import type { Bookplate } from "@/domain/bookplate";
import type { ShelfLook } from "@/domain/shelf-look";
import { savePageAction } from "./actions";
import { BookplateSection } from "./bookplate-editor";
import { Choice, LibraryPicker, Part, Section, SingleStep, StepList } from "./editor-parts";
import { GlowPicker, ModePicker, useLookPreview } from "./look-editor";
import { ShelfLookSection } from "./shelf-look-editor";
import { ArrangeSection, FavoritesSection, FeaturedSection, PromptsSection } from "./showcase-editor";

/** Save stays in reach while the page scrolls, above the phone's tab bar. */
const saveBar =
  "sticky bottom-[calc(max(1rem,env(safe-area-inset-bottom))+4.5rem)] z-10 flex w-fit flex-wrap gap-2 rounded-full border border-line bg-surface-raised p-1.5 shadow-lg sm:bottom-4";

/** A color well plus its hex, for a custom accent or backdrop. */
function ColorField({ label, value, onChange }: { label: string; value: string; onChange: (hex: string) => void }) {
  const [text, setText] = useState(value);
  const [shown, setShown] = useState(value);
  if (value !== shown) {
    setShown(value);
    setText(value);
  }
  return (
    <div className="flex items-center gap-2">
      <input
        type="color"
        value={value}
        onChange={(e) => onChange(e.target.value)}
        aria-label={label}
        className="size-11 shrink-0 cursor-pointer rounded-xl border border-line bg-transparent p-1"
      />
      <Input
        value={text}
        maxLength={7}
        onChange={(e) => {
          setText(e.target.value);
          const hex = normalizeHex(e.target.value);
          if (hex) onChange(hex);
        }}
        aria-label={`${label}, as a hex code`}
        className="w-28 font-mono"
        spellCheck={false}
      />
    </div>
  );
}

/** A scrap of your page with one card on it, as each choice would look. */
function CardSwatch({ theme }: { theme: PageTheme }) {
  return (
    <span aria-hidden className={cn("relative flex h-12 w-full items-center justify-center overflow-hidden rounded-lg border border-line bg-bg", themeClasses(theme))} style={themeStyle(theme)}>
      <span className={cn("absolute inset-0", washStops(theme) ? "bg-page-wash" : "bg-page-backdrop opacity-(--theme-wash)")} />
      <span className="relative flex h-7 w-3/4 flex-col justify-center gap-1 rounded-md border border-line-strong bg-surface px-2">
        <span className="h-1 w-3/5 rounded-full bg-ink" />
        <span className="h-1 w-full rounded-full bg-ink-faint" />
      </span>
    </span>
  );
}

export function PageEditor({
  page,
  username,
  name,
  genres: savedGenres,
  only,
}: {
  page: MyPage;
  username: string;
  name: string;
  genres: string[];
  /** Just this step (Bookcase look from your bookcase, Theme from Settings): saving goes back to where it was opened. */
  only?: "shelf-look" | "theme";
}) {
  const router = useRouter();
  const back = useWayBack(only === "theme" ? { href: "/settings#appearance", label: "Settings" } : { href: "/shelf", label: "Library" });
  const [bookplate, setBookplate] = useState<Bookplate | null>(page.bookplate);
  const [shelfLook, setShelfLook] = useState<ShelfLook>(page.shelfLook);
  const [status, setStatus] = useState(page.status.text);
  const [pinned, setPinned] = useState(page.status.pinned);
  const [theme, setTheme] = useState<PageTheme>(page.theme);
  const [appWide, setAppWide] = useState(page.appWide);
  // Night or Paper and the cover glow are your account's, not your page's: only you see them.
  const [look, setLook] = useState<AppLook>(page.look);
  const [savedLook, setSavedLook] = useState<AppLook>(page.look);
  const lookPreview = useLookPreview(page.look);
  // Custom colors are remembered while you try presets, and saved only when picked.
  const [accentColor, setAccentColor] = useState(page.theme.accentColor ?? DEFAULT_CUSTOM_ACCENT);
  const [backdropColor, setBackdropColor] = useState(page.theme.backdropColor ?? DEFAULT_CUSTOM_BACKDROP);
  const [cardColor, setCardColor] = useState(page.theme.cardColor ?? DEFAULT_CUSTOM_CARD);
  const [top, setTop] = useState<SpaceBook[]>(page.topBooks);
  const [themeBook, setThemeBook] = useState<SpaceBook | null>(
    page.themeBookId ? (page.library.find((b) => b.id === page.themeBookId) ?? null) : null,
  );
  const [note, setNote] = useState(page.themeNote);
  const [panels, setPanels] = useState<PagePanels>(page.panels);
  const [authors, setAuthors] = useState(page.favoriteAuthors);
  const [series, setSeries] = useState(page.favoriteSeries);
  const [genres, setGenres] = useState(savedGenres);
  const [prompts, setPrompts] = useState<PromptAnswer[]>(page.prompts);
  const [reviewId, setReviewId] = useState(page.featuredReviewId ?? "");
  const [shelfId, setShelfId] = useState(page.featuredShelfId ?? "");
  const [pending, start] = useTransition();
  const [result, setResult] = useState<{ error?: string; saved?: number }>({});
  // What a "Book cover" backdrop glows with: the theme book, else the first Top 8 book.
  const coverBook = themeBook ?? top[0] ?? null;
  const statusChanged = status.trim() !== page.status.text;
  const shownTheme: PageTheme = {
    ...theme,
    accentColor: theme.accent === "custom" ? accentColor : null,
    backdropColor: theme.backdrop === "custom" ? backdropColor : null,
    cardColor: theme.cards === "custom" ? cardColor : null,
  };
  const preset = presetFor(shownTheme);
  const resolved = resolveAccent(shownTheme);
  const nudged = resolved?.picked
    ? [resolved.night !== resolved.picked && "lighter on Night", resolved.paper !== resolved.picked && "darker on Paper"].filter(Boolean)
    : [];

  function changeLook(changes: Partial<AppLook>) {
    const next = { ...look, ...changes };
    setLook(next);
    lookPreview.show(next);
  }

  function save() {
    start(async () => {
      const saved = await savePageAction({
        status,
        pinned,
        backdrop: shownTheme.backdrop,
        accent: shownTheme.accent,
        font: shownTheme.font,
        accentColor: shownTheme.accentColor,
        backdropColor: shownTheme.backdropColor,
        cards: page.cardsReady ? { style: shownTheme.cards, color: shownTheme.cardColor } : undefined,
        appWide,
        // Only when it moved, so this browser's copy never overwrites a change made on the phone.
        look: sameLook(look, savedLook) ? undefined : look,
        themeBookId: themeBook?.id ?? "",
        themeNote: note,
        topBooks: top.map((b) => b.id),
        bookplate: page.bookplateReady ? bookplate : undefined,
        shelfLook: page.shelfLookReady ? shelfLook : undefined,
        showcase: page.showcaseReady
          ? {
              panelOrder: panels.order,
              panelsHidden: panels.hidden,
              favoriteAuthors: authors,
              favoriteSeries: series,
              favoriteGenres: genres,
              prompts,
              featuredReviewId: reviewId,
              featuredShelfId: shelfId,
            }
          : undefined,
      });
      setResult(saved);
      if (!saved.error && !sameLook(look, savedLook)) {
        setSavedLook(look);
        lookPreview.keep(look);
      }
      if (only && !saved.error) router.push(back.href);
    });
  }

  // The one place for how Book Worms looks: it used to be half here and half in Settings.
  const themeStep = (
    <Section
      id="theme"
      title="Theme"
      value={[LABELS.theme[look.theme], PRESETS.find((p) => p.id === preset)?.label ?? "Your own", themeBook?.title].filter(Boolean).join(", ")}
      hint="How Book Worms looks, all in one place. Friends see the backdrop, cards, accent and font on your page. Night or Paper and the cover glow are only for you."
    >
      <div className={cn("relative isolate overflow-hidden rounded-2xl border border-line p-5", themeClasses(shownTheme))} style={themeStyle(shownTheme)}>
        {theme.backdrop === "cover" && coverBook?.cover_url ? (
          // eslint-disable-next-line @next/next/no-img-element -- a blurred wash of a catalog cover, like CoverBackdrop
          <img src={storedCoverSrc(coverBook.cover_url)} alt="" aria-hidden className="absolute inset-0 -z-10 size-full scale-125 object-cover opacity-60 blur-2xl saturate-150" />
        ) : (
          <div aria-hidden className={cn("absolute inset-0 -z-10", washStops(shownTheme) ? "bg-page-wash" : "bg-page-backdrop opacity-(--theme-wash)")} />
        )}
        <p className="font-page text-2xl font-semibold text-ink">How your page looks</p>
        <div className="glass mt-3 flex flex-col gap-3 rounded-2xl p-4">
          <p className="flex items-center gap-2 text-sm italic text-ink">
            <span aria-hidden className="bg-page-accent size-2.5 rounded-full" />
            {status.trim() || "Your status line"}
          </p>
          <p className="text-sm text-ink-muted">Small text on a card</p>
          <div className="flex flex-wrap items-center gap-3">
            <span className={buttonClasses({ size: "sm" })}>A button</span>
            <span className="text-sm font-medium text-accent underline underline-offset-2">A link</span>
          </div>
        </div>
      </div>
      {theme.backdrop === "cover" && (
        <p className="text-sm text-ink-muted">
          {coverBook
            ? `Your page glows with the colors of ${coverBook.title}.`
            : "Pick a theme book or a Top 8 book and your page glows with its cover."}
        </p>
      )}
      <ModePicker value={look.theme} onChange={(mode) => changeLook({ theme: mode })} />
      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">Ready-made themes</legend>
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
          {PRESETS.map((p) => (
            <Choice key={p.id} selected={preset === p.id} onClick={() => setTheme({ ...theme, ...p.theme })}>
              <span aria-hidden className={cn("bg-page-backdrop relative h-10 w-full rounded-lg", `page-backdrop-${p.theme.backdrop}`)}>
                <span className={cn("bg-page-accent absolute right-1.5 bottom-1.5 size-4 rounded-full ring-2 ring-surface", `page-accent-${p.theme.accent}`)} />
              </span>
              {p.label}
            </Choice>
          ))}
          <Choice selected={preset === null} onClick={() => setTheme({ ...theme, accent: "custom", backdrop: "custom" })}>
            <span aria-hidden className="relative h-10 w-full rounded-lg" style={{ backgroundImage: customBackdropCss(backdropColor) }}>
              <span className="absolute right-1.5 bottom-1.5 size-4 rounded-full ring-2 ring-surface" style={{ backgroundColor: accentColor }} />
            </span>
            Your own
          </Choice>
        </div>
      </fieldset>
      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">Backdrop</legend>
        <div className="grid grid-cols-4 gap-2 sm:grid-cols-8">
          {BACKDROPS.map((b) => (
            <Choice key={b} selected={theme.backdrop === b} onClick={() => setTheme({ ...theme, backdrop: b })}>
              <span aria-hidden className={cn("bg-page-backdrop h-8 w-full rounded-lg", `page-backdrop-${b}`)} />
              {BACKDROP_LABELS[b]}
            </Choice>
          ))}
          <Choice selected={theme.backdrop === "custom"} onClick={() => setTheme({ ...theme, backdrop: "custom" })}>
            <span aria-hidden className="h-8 w-full rounded-lg" style={{ backgroundImage: customBackdropCss(backdropColor) }} />
            Custom
          </Choice>
        </div>
        {theme.backdrop === "custom" && <ColorField label="Backdrop color" value={backdropColor} onChange={setBackdropColor} />}
      </fieldset>
      {page.cardsReady && (
        <fieldset className="flex flex-col gap-2">
          <legend className="pb-2 text-sm font-medium text-ink">Cards</legend>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
            {CARD_STYLES.map((c) => (
              <Choice key={c} selected={theme.cards === c} onClick={() => setTheme({ ...theme, cards: c })}>
                <CardSwatch theme={{ ...shownTheme, cards: c, cardColor: c === "custom" ? cardColor : null }} />
                {CARD_LABELS[c]}
              </Choice>
            ))}
          </div>
          <p className="text-sm text-ink-muted">{CARD_HINTS[theme.cards]}</p>
          {theme.cards === "custom" && <ColorField label="Card color" value={cardColor} onChange={setCardColor} />}
        </fieldset>
      )}
      <div className={themeClasses(shownTheme)} style={themeStyle(shownTheme)}>
        <GlowPicker value={look} washes={washStops(shownTheme) !== null} onChange={changeLook} />
      </div>
      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">Accent</legend>
        <div className="grid grid-cols-4 gap-2 sm:grid-cols-7">
          {ACCENTS.map((a) => (
            <Choice key={a} selected={theme.accent === a} onClick={() => setTheme({ ...theme, accent: a })}>
              <span aria-hidden className={cn("bg-page-accent size-6 rounded-full", `page-accent-${a}`)} />
              {ACCENT_LABELS[a]}
            </Choice>
          ))}
          <Choice selected={theme.accent === "custom"} onClick={() => setTheme({ ...theme, accent: "custom" })}>
            <span aria-hidden className="size-6 rounded-full" style={{ backgroundColor: accentColor }} />
            Custom
          </Choice>
        </div>
        {theme.accent === "custom" && (
          <>
            <ColorField label="Accent color" value={accentColor} onChange={setAccentColor} />
            {nudged.length > 0 && (
              <p className="text-sm text-ink-muted" aria-live="polite">
                We made your color a little {nudged.join(" and ")} so buttons and links stay easy to read. The hue stays yours.
              </p>
            )}
          </>
        )}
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
      <label className="flex items-start justify-between gap-4 rounded-2xl border border-line p-4">
        <span>
          <span className="block text-sm font-medium text-ink">Use these colors across the app</span>
          <span className="block text-sm text-ink-muted">
            Your Home, Library, Social and You take your backdrop, cards, accent and font too. Only you see them there; friends see them on your page. Books you read keep their own Paper or Night.
          </span>
        </span>
        <input type="checkbox" role="switch" checked={appWide} onChange={(e) => setAppWide(e.target.checked)} className="mt-1 size-5 shrink-0 accent-accent" />
      </label>

      <Part id="theme-book" title="Theme book" hint="One book that sums you up, shown big near the top of your page, with a line about it.">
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
      </Part>
    </Section>
  );

  if (only) {
    return (
      <div className="flex flex-col gap-6">
        <SingleStep>
          {only === "theme" ? themeStep : <ShelfLookSection value={shelfLook} earned={page.keepsakesEarned} onChange={setShelfLook} />}
        </SingleStep>
        {result.error && <Alert tone="danger">{result.error}</Alert>}
        <div className={saveBar}>
          <Button type="button" onClick={save} disabled={pending}>
            {pending ? "Saving…" : "Save"}
          </Button>
          <ButtonLink href={back.href} variant="secondary">
            Cancel
          </ButtonLink>
        </div>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-6">
      <StepList>
        <Section id="status" title="Status line" value={status.trim() || "None"} hint="A line under your name, like an away message. It disappears after 7 days unless you pin it.">
          <Input
            value={status}
            maxLength={STATUS_MAX}
            onChange={(e) => setStatus(e.target.value)}
            placeholder="Ch. 32 of Wind and Truth, do not talk to me"
            aria-label="Status line"
          />
          <div className="flex flex-wrap items-center justify-between gap-3 text-sm">
            <label className="flex min-h-11 items-center gap-2 text-ink">
              <input type="checkbox" checked={pinned} onChange={(e) => setPinned(e.target.checked)} className="size-5 shrink-0 accent-accent" />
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

        {page.bookplateReady && <BookplateSection value={bookplate} name={name} onChange={setBookplate} />}

        {themeStep}

        {page.shelfLookReady && <ShelfLookSection value={shelfLook} earned={page.keepsakesEarned} onChange={setShelfLook} />}

        <Section id="top8" title="Top 8" value={top.length > 0 ? `${top.length} of ${TOP_BOOKS_MAX}` : "None"} hint={`Up to ${TOP_BOOKS_MAX} all-time favorites, in your order. Friends who can see your library see them.`}>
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

        {page.showcaseReady && (
          <>
            <FavoritesSection page={page} authors={authors} series={series} genres={genres} onAuthors={setAuthors} onSeries={setSeries} onGenres={setGenres} />
            <PromptsSection prompts={prompts} onChange={setPrompts} />
            <FeaturedSection page={page} reviewId={reviewId} onReview={setReviewId} shelfId={shelfId} onShelf={setShelfId} />
            <ArrangeSection panels={panels} onChange={setPanels} />
          </>
        )}
      </StepList>

      {result.error && <Alert tone="danger">{result.error}</Alert>}
      {result.saved && !result.error && <Alert tone="success">Saved. Your page is updated.</Alert>}
      <div className={saveBar}>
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
