import Link from "next/link";
import type { CSSProperties, ReactNode } from "react";
import { MorphCover } from "@/components/cover-morph";
import { LitBook, smallerCover } from "@/components/ui/book-cover";
import { withAlpha } from "@/domain/color";
import { displayText } from "@/domain/moderation";
import { storedCoverSrc } from "@/domain/stored-covers";
import { CoverBackdrop, GlowLayers } from "@/components/cover-backdrop";
import { backdropBooks, statusAge, type PageTheme, type ProfileSpace, type SpaceBook } from "@/domain/profile-space";
import { cn } from "@/lib/cn";
import { ACCENT_INK, CARD_BASE, SUNKEN_COLOR, cardFill, cardTint, customBackdropCss, isWashed, mix, pageColors, pagePlain, resolveAccent, shelfBackColor, shelfColorBack, shelfHaze, textMode, textTones, trueColor, washStops } from "@/domain/app-theme";
import { BookMenu } from "@/components/book-menu";

/**
 * The classes that carry a theme to everything inside it (see "Profile themes" in globals.css).
 * The accent is always the resolved one (themeStyle), so it reads at 4.5:1 over the backdrop.
 * `sample`: a small picture of a page inside another one, which leaves the app's top bar alone.
 */
export function themeClasses(theme: PageTheme, scope: "page" | "app" | "sample" = "page"): string {
  const accent = resolveAccent(theme) ? "custom" : "cream";
  const own = trueColor(theme);
  // Which text reads on a page of this color, for what lies on the page but outside it (the app's top bar).
  const ink = own && scope === "page" ? (textMode(own) === "night" ? " page-ink-light" : " page-ink-dark") : "";
  return `${scope === "app" ? "app" : "page"}-themed page-backdrop-${theme.backdrop} page-accent-${accent} page-font-${theme.font}${isWashed(theme) ? " washed" : ""}${washStops(theme) ? " color-filled" : ""}${theme.cards !== "match" || trueColor(theme) ? " carded" : ""}${own ? " true-color" : ""}${ink}`;
}

/** The theme's colors as CSS variables: the readable accent, the page's color and the cards' for each mode, a custom backdrop. */
export function themeStyle(theme: PageTheme): CSSProperties {
  const accent = resolveAccent(theme);
  const style: Record<string, string> = {};
  if (accent) {
    style["--pa-night"] = accent.night;
    style["--pa-paper"] = accent.paper;
  }
  if (theme.backdrop === "custom" && theme.backdropColor) style["--page-backdrop"] = customBackdropCss(theme.backdropColor);
  for (const mode of ["night", "paper"] as const) {
    if (isWashed(theme)) {
      const plain = pagePlain(theme, mode);
      style[`--wash-bg-${mode}`] = plain.bg;
      style[`--wash-raised-${mode}`] = plain.raised;
      style[`--shelf-back-${mode}`] = shelfBackColor(theme, mode);
    }
    const page = pageColors(theme, mode);
    if (page) style[`--wash-${mode}`] = `linear-gradient(140deg, ${page.join(", ")})`;
    const haze = shelfHaze(theme, mode);
    // "initial" on a page of the app's own look, so the haze of the theme around it doesn't reach in.
    style[`--haze-${mode}`] = haze ? withAlpha(haze.color, haze.alpha) : "initial";
    const card = cardFill(theme, mode);
    if (card) {
      style[`--card-${mode}`] = card;
      // The Color shelf back follows the cards (shelfColorBack).
      style[`--shelf-color-${mode}`] = shelfColorBack(theme, mode);
    }
  }
  const own = trueColor(theme);
  if (own) Object.assign(style, trueColorStyle(theme, own));
  return style as CSSProperties;
}

/** The page's text over a color you picked, the same in Night and Paper (`.true-color` in globals.css), and its see-through cards. */
function trueColorStyle(theme: PageTheme, own: string): Record<string, string> {
  const mode = textMode(own);
  const tones = textTones(theme, "page")!;
  const accent = resolveAccent(theme)?.page ?? tones.ink;
  // softOn() in app-theme.ts, as a see-through color.
  const soft = (color: string) => withAlpha(mode === "night" ? mix("#000000", color, 0.3) : color, tones.soft);
  const style: Record<string, string> = {
    "--on-scheme": mode === "night" ? "dark" : "light",
    "--on-ink": tones.ink,
    "--on-ink-muted": withAlpha(tones.ink, tones.muted),
    "--on-ink-faint": withAlpha(tones.ink, tones.faint),
    "--on-field-edge": withAlpha(tones.ink, tones.edge),
    "--on-surface-sunken": withAlpha(SUNKEN_COLOR[mode], tones.sunken),
    "--on-success": tones.success,
    "--on-success-soft": soft(tones.success),
    "--on-warning": tones.warning,
    "--on-warning-soft": soft(tones.warning),
    "--on-danger": tones.danger,
    "--on-danger-soft": soft(tones.danger),
    "--on-accent": accent,
    "--on-accent-hover": mode === "night" ? mix(accent, "#ffffff", 0.18) : mix(accent, "#000000", 0.15),
    "--on-accent-ink": ACCENT_INK[mode],
    "--on-accent-soft": soft(accent),
    "--on-focus": tones.focus,
    "--on-ring-streak": tones.ring,
  };
  // A pane of Night's or Paper's own card color, so the cover glow still shows through.
  if (theme.cards === "match")
    for (const m of ["night", "paper"] as const) style[`--card-${m}`] = withAlpha(CARD_BASE[m], 1 - cardTint(own, m));
  return style;
}

/**
 * The theme's backdrop behind the whole profile, fixed to the window like Home's cover glow.
 * The reader's theme book and Top 8 glow over the theme's color, or on their own with "Book cover".
 * It sits one layer above the app's own backdrop (z -9), so a friend's page shows their backdrop
 * over yours.
 */
export function PageBackdrop({ space }: { space: ProfileSpace }) {
  const books = backdropBooks(space);
  const washed = washStops(space.theme) !== null;
  if (books.length > 0) return <CoverBackdrop book={books[0]} shelf={books.slice(1)} className="-z-[9]" wash={washed ? "page" : "none"} />;
  return <ThemeWash className="-z-[9]" washed={washed} />;
}

/**
 * A theme's backdrop color filling the window, for screens with no cover glow of their own (a
 * page in the app's own look, `washed` false, gets the soft brand glow instead). Also behind your whole app when your theme reaches it
 * (src/app/(app)/layout.tsx), underneath a page's cover glow, which carries the same wash
 * under its cover.
 */
export function ThemeWash({ className = "-z-10", layer = "page", washed = true }: { className?: string; layer?: "app" | "page"; washed?: boolean }) {
  return (
    <div aria-hidden data-backdrop-layer={layer} className={cn("pointer-events-none fixed inset-0 transform-gpu overflow-hidden bg-bg [contain:strict]", className)}>
      {washed ? <div className="bg-page-wash absolute inset-0" /> : <GlowLayers />}
      <div className="absolute inset-0 bg-grain" />
    </div>
  );
}

/**
 * The profile's header: a glass panel over the page's backdrop, edged in its accent. With
 * `banner` books (src/domain/favorite-books.ts) their covers run in a band behind the top of
 * the card and fade out above the name; without, a line in the accent.
 */
export function ThemedHeader({ banner = [], className, children }: { banner?: SpaceBook[]; className?: string; children: ReactNode }) {
  return (
    <header
      data-banner={banner.length > 0 || undefined}
      className={cn("group/header glass relative overflow-hidden rounded-[28px] p-card data-banner:pt-(--banner-h)", className)}
      style={{ borderColor: "color-mix(in srgb, var(--page-accent) 45%, transparent)" }}
    >
      {banner.length > 0 ? <CoverBanner books={banner} /> : <div aria-hidden className="bg-page-accent absolute inset-x-0 top-0 h-1" />}
      {children}
    </header>
  );
}

/** Enough covers for two rows across the widest header; a short list goes round again. */
const BANNER_TILES = 28;

/** Two leaning rows of covers. Decoration: the books themselves are further down the page. */
function CoverBanner({ books }: { books: SpaceBook[] }) {
  return (
    <div aria-hidden className="cover-banner">
      <div>
        {Array.from({ length: BANNER_TILES }, (_, i) => books[i % books.length]).map(
          (b, i) =>
            b.cover_url && (
              // eslint-disable-next-line @next/next/no-img-element -- covers come from our own storage or Open Library
              <img key={i} src={storedCoverSrc(smallerCover(b.cover_url))} alt="" referrerPolicy="no-referrer" decoding="async" fetchPriority="low" />
            ),
        )}
      </div>
    </div>
  );
}

/** A profile's picture at the top of its header: larger over a banner, hanging up into it. */
export function HeaderPicture({ children }: { children: ReactNode }) {
  return <div className="header-picture flex shrink-0">{children}</div>;
}

/** Section title in the page's heading font, with a short rule in its accent. */
export function PageHeading({ id, children, className }: { id?: string; children: ReactNode; className?: string }) {
  return (
    <h2 id={id} className={cn("font-page flex items-center gap-3 text-3xl font-semibold tracking-tight", className)}>
      <span aria-hidden className="bg-page-accent h-6 w-1.5 shrink-0 rounded-full" />
      {children}
    </h2>
  );
}

/** "Ch. 32, do not talk to me" under the name, like an away message. */
export function StatusLine({ status, filterProfanity }: { status: NonNullable<ProfileSpace["status"]>; filterProfanity: boolean }) {
  return (
    <p className="flex flex-wrap items-center gap-x-2 gap-y-1 pt-1 text-ink">
      <span aria-hidden className="bg-page-accent size-2.5 shrink-0 rounded-full" />
      <span className="italic">{displayText(status.text, filterProfanity)}</span>
      <span className="text-xs text-ink-faint">{statusAge(status)}</span>
    </p>
  );
}

/** A Top 8 with its numbers; `children` draws each cover (a link into the app, or just the picture). */
export function TopBooks({ books, children }: { books: SpaceBook[]; children: (book: SpaceBook) => ReactNode }) {
  return (
    <ol className="grid grid-cols-4 gap-3 sm:grid-cols-8">
      {books.map((b, i) => (
        <li key={b.id} className="relative">
          {children(b)}
          <span
            aria-hidden
            className="bg-page-accent absolute -left-1.5 -top-1.5 flex size-6 items-center justify-center rounded-full text-xs font-bold text-accent-ink shadow-md"
          >
            {i + 1}
          </span>
          <span className="sr-only">Number {i + 1}: {b.title}</span>
        </li>
      ))}
    </ol>
  );
}

/** Up to eight favorite books, in the owner's order. */
export function TopEight({ books, isMe, firstName }: { books: ProfileSpace["top_books"]; isMe: boolean; firstName: string }) {
  if (books.length === 0 && !isMe) return null;
  return (
    <section aria-labelledby="top8-title" className="flex flex-col gap-4">
      <div className="flex items-baseline justify-between gap-3">
        <PageHeading id="top8-title">{isMe ? "Your Top 8" : `${firstName}'s Top 8`}</PageHeading>
        {isMe && (
          <Link href="/profile/customize#top8" className="tap-target text-sm font-medium text-ink underline-offset-2 hover:underline">
            {books.length ? "Change" : "Pick your Top 8"}
          </Link>
        )}
      </div>
      {books.length === 0 ? (
        // One way in: "Pick your Top 8" on the heading's line, as on iPhone.
        <p className="glass rounded-2xl p-card text-sm text-ink-muted">
          Your eight all-time favorite books, in your order, right at the top of your page.
        </p>
      ) : (
        <TopBooks books={books}>
          {(b) => (
            <BookMenu bookId={b.id} title={b.title} compact>
              <Link href={`/books/${b.id}`} className="block rounded-[6px]" title={b.title}>
                <LitBook>
                  <MorphCover bookId={b.id} title={b.title} authors={b.authors} src={b.cover_url} className="w-full" />
                </LitBook>
              </Link>
            </BookMenu>
          )}
        </TopBooks>
      )}
    </section>
  );
}

/** The theme book: its cover, small, with the owner's line about it. Kept low: it is the first thing under the header. */
export function ThemeBook({
  book,
  isMe,
  filterProfanity,
}: {
  book: NonNullable<ProfileSpace["theme_book"]>;
  isMe: boolean;
  filterProfanity: boolean;
}) {
  return (
    <section aria-labelledby="theme-book-title" className="glass flex items-center gap-4 rounded-[28px] p-card">
      <BookMenu bookId={book.id} title={book.title} compact className="shrink-0">
        <Link href={`/books/${book.id}`} className="block rounded-[6px]">
          <LitBook>
            <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-12 sm:w-14" />
          </LitBook>
        </Link>
      </BookMenu>
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        <p id="theme-book-title" className="text-page-accent text-xs font-semibold uppercase tracking-wider">
          Theme book
        </p>
        <Link href={`/books/${book.id}`} className="font-page text-lg font-semibold leading-tight text-ink hover:underline">
          {book.title}
        </Link>
        {book.authors.length > 0 && <p className="text-sm text-ink-muted">{book.authors.join(", ")}</p>}
        {book.note && <p className="pt-1 text-sm text-ink">&ldquo;{displayText(book.note, filterProfanity)}&rdquo;</p>}
      </div>
      {isMe && (
        <Link href="/profile/customize#theme-book" className="tap-target shrink-0 text-sm font-medium text-ink underline-offset-2 hover:underline">
          Change
        </Link>
      )}
    </section>
  );
}
