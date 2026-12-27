"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { useWayBack } from "@/components/back-trail";
import { BookCover } from "@/components/ui/book-cover";
import { Alert } from "@/components/ui/alert";
import { Button, ButtonLink } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { themeClasses, themeStyle } from "@/components/profile-space";
import {
  BACKDROP_STOPS,
  DEFAULT_CUSTOM_ACCENT,
  DEFAULT_CUSTOM_BACKDROP,
  DEFAULT_CUSTOM_CARD,
  PRESETS,
  PRESET_ACCENTS,
  presetFor,
  resolveAccent,
  textMode,
  washStops,
} from "@/domain/app-theme";
import {
  ACCENT_LABELS,
  BACKDROP_LABELS,
  CARD_HINTS,
  CARD_LABELS,
  CARD_STYLES,
  FONT_LABELS,
  HEADING_FONTS,
  STATUS_MAX,
  THEME_BOOK_HINT,
  THEME_NOTE_MAX,
  TOP_BOOKS_MAX,
  addFavorite,
  coverGlowLine,
  moveBook,
  statusUntil,
  type PageTheme,
  type SpaceBook,
} from "@/domain/profile-space";
import type { PagePanels, PromptAnswer } from "@/domain/profile-showcase";
import { LABELS, sameLook, type AppLook } from "@/domain/settings";
import { cn } from "@/lib/cn";
import type { MyPage } from "@/lib/profile-space";
import type { Bookplate } from "@/domain/bookplate";
import type { ShelfLook } from "@/domain/shelf-look";
import { savePageAction } from "./actions";
import { BookplateSection } from "./bookplate-editor";
import { Choice, LibraryPicker, Part, Section, SingleStep, StepList } from "./editor-parts";
import { FavoriteBookPicker } from "./favorites-picker";
import { GlowPicker, ModePicker, useLookPreview } from "./look-editor";
import { ShelfLookSection } from "./shelf-look-editor";
import { ColorField, PresetPicker, ThemeSample } from "./theme-picker";
import { ArrangeSection, FavoritesSection, FeaturedSection, PromptsSection } from "./showcase-editor";

/** Save stays in reach while the page scrolls, above the phone's tab bar. */
const saveBar =
  "sticky bottom-[calc(max(1rem,env(safe-area-inset-bottom))+4.5rem)] z-10 flex w-fit flex-wrap gap-2 rounded-full border border-line bg-surface-raised p-1.5 shadow-lg sm:bottom-4";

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
  /** Just this step (Bookcase look from your bookcase, Theme from Settings, with Bookcase look over it): saving goes back to where it was opened. */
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
  const [themeBook, setThemeBook] = useState<SpaceBook | null>(page.themeBook);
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
  // What your theme glows with: the theme book, else the first Top 8 book.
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
    ? [
        resolved.night !== resolved.picked && `lighter on Night${resolved.page ? " cards" : ""}`,
        resolved.paper !== resolved.picked && `darker on Paper${resolved.page ? " cards" : ""}`,
        resolved.page && resolved.page !== resolved.picked && `${textMode(backdropColor) === "night" ? "lighter" : "darker"} on the page`,
      ].filter((s) => !!s)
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
        shelfLook: page.shelfLookReady ? { ...shelfLook, back: page.shelfBackReady ? shelfLook.back : undefined, edge: page.shelfEdgeReady ? shelfLook.edge : undefined } : undefined,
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
      <ThemeSample theme={shownTheme} cover={coverBook?.cover_url ?? null} status={status.trim()} />
      {theme.backdrop !== "glow" && look.backdrop_style !== "plain" && (
        <p className="text-sm text-ink-muted">
          {coverGlowLine(coverBook?.title, appWide)}
        </p>
      )}
      <ModePicker value={look.theme} onChange={(mode) => changeLook({ theme: mode })} />
      <PresetPicker theme={shownTheme} accentColor={accentColor} backdropColor={backdropColor} onPick={(changes) => setTheme({ ...theme, ...changes })} />
      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">Backdrop</legend>
        <ColorField
          label="Backdrop color"
          value={theme.backdrop === "custom" ? backdropColor : (BACKDROP_STOPS[theme.backdrop]?.[0] ?? backdropColor)}
          onChange={(hex) => {
            setBackdropColor(hex);
            setTheme({ ...theme, backdrop: "custom" });
          }}
        />
        <p className="text-sm text-ink-muted">
          {theme.backdrop === "custom" ? "Your own color fills the page, exactly as you picked it. Night or Paper changes the cards." : `Now: ${BACKDROP_LABELS[theme.backdrop]}, from the ready-made themes. Pick a color to use your own.`}
        </p>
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
      <div className={cn(themeClasses(shownTheme), "on-card")} style={themeStyle(shownTheme)}>
        <GlowPicker value={look} washes={washStops(shownTheme) !== null} onChange={changeLook} />
      </div>
      <fieldset className="flex flex-col gap-2">
        <legend className="pb-2 text-sm font-medium text-ink">Accent</legend>
        <ColorField
          label="Accent color"
          value={theme.accent === "custom" ? accentColor : PRESET_ACCENTS[theme.accent].night}
          onChange={(hex) => {
            setAccentColor(hex);
            setTheme({ ...theme, accent: "custom" });
          }}
        />
        <p className="text-sm text-ink-muted" aria-live="polite">
          {theme.accent !== "custom"
            ? `Now: ${ACCENT_LABELS[theme.accent]}, from the ready-made themes. Pick a color to use your own.`
            : nudged.length > 0
              ? `We made your color a little ${nudged.join(", ").replace(/, ([^,]*)$/, " and $1")} so buttons and links stay easy to read. The hue stays yours.`
              : "The color of buttons, links and little touches."}
        </p>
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
            Your Home, Library, Social and You take your backdrop, cards, accent and font too. Only you see them there; friends see them on your page. In the iPhone app the reader&apos;s buttons and menus match too, and the page you read keeps its own Paper or Night.
          </span>
        </span>
        <input type="checkbox" role="switch" checked={appWide} onChange={(e) => setAppWide(e.target.checked)} className="mt-1 size-5 shrink-0 accent-accent" />
      </label>

      <Part id="theme-book" title="Theme book" hint={THEME_BOOK_HINT}>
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

  const shelfLookStep = page.shelfLookReady && (
    <ShelfLookSection value={shelfLook} earned={page.keepsakesEarned} backReady={page.shelfBackReady} edgeReady={page.shelfEdgeReady} onChange={setShelfLook} />
  );

  if (only) {
    return (
      <div className="flex flex-col gap-6">
        {/* Theme and colors in Settings has your bookcase's look too, folded so the theme isn't pushed down. */}
        {only === "theme" && shelfLookStep && <StepList>{shelfLookStep}</StepList>}
        <SingleStep>{only === "theme" ? themeStep : shelfLookStep}</SingleStep>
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

        {shelfLookStep}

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
            <FavoriteBookPicker library={page.library} picked={top} onPick={(b) => setTop((now) => addFavorite(now, b))} />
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
