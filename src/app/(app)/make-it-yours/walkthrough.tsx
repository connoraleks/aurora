"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { useWayBack } from "@/components/back-trail";
import { rememberMakeItYours } from "@/components/make-it-yours-seen";
import { PicturePicker } from "@/components/picture-picker";
import { ProfilePictureMark } from "@/components/profile-picture";
import { KeepsakeMark, ShelfSample } from "@/components/shelf-look";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { CardCloseButton } from "@/components/ui/card-close";
import { holdWhatsNew } from "@/components/whats-new";
import { DEFAULT_CUSTOM_ACCENT, DEFAULT_CUSTOM_BACKDROP, presetFor } from "@/domain/app-theme";
import { MAKE_IT_YOURS_INTRO, type MakeItYoursStep } from "@/domain/make-it-yours";
import type { Bookplate } from "@/domain/bookplate";
import { PICTURE_SHOWN_IN, PROFILE_PICTURES, readyPictureLabel, type ReadyPicture } from "@/domain/profile-picture";
import { TOP_BOOKS_MAX, addFavorite, type PageTheme, type SpaceBook } from "@/domain/profile-space";
import type { AppLook } from "@/domain/settings";
import type { ShelfLook } from "@/domain/shelf-look";
import { APP_STORE_URL } from "@/domain/site";
import { cn } from "@/lib/cn";
import { savePicksAction, type PicksInput } from "../profile/customize/actions";
import { FavoriteBookPicker, FavoriteCovers, GenreChips } from "../profile/customize/favorites-picker";
import { ModePicker, useLookPreview } from "../profile/customize/look-editor";
import { ShelfBackPicker, sampleShelfLabel, ShelfEdgePicker, ShelfStylePicker, Spines } from "../profile/customize/shelf-look-editor";
import { ColorField, PresetPicker, ThemeSample } from "../profile/customize/theme-picker";
import { markMakeItYoursSeenAction } from "./actions";

/** Whose picture it is: their picture now, and their bookplate when they have one. */
type Me = { id: string; name: string; picture: string | null; plate: Bookplate | null };
type Picks = { genres: string[]; topBooks: SpaceBook[]; theme: PageTheme; look: AppLook; shelfLook: ShelfLook };

const WORDS: Record<MakeItYoursStep, { title: string; detail: string }> = {
  genres: { title: "What do you like to read?", detail: "Your favorites show on your page, and Discover looks for more like them." },
  books: { title: "Pick your favorite books", detail: "Up to eight, for your page's Top 8. They don't go in your Library, so add what you've read there whenever you like." },
  theme: { title: "Pick a theme", detail: "It colors the whole app, and friends see it on your page." },
  picture: { title: "Choose your picture", detail: "Friends and clubs see it beside your name." },
  bookcase: { title: "Set up your bookcase", detail: "Your Library stands on these shelves, and friends see them on your page." },
  more: { title: "More to make yours", detail: "Open any of these now. This walkthrough stays in Settings, under Appearance." },
};

const MORE: { title: string; detail: string; href: string }[] = [
  { title: "Your page", detail: "Your status line, bookplate, favorite authors and more", href: "/profile/customize" },
  { title: "Keepsakes", detail: "Earn them with stamps and set them out among your books", href: "/profile/customize/bookcase" },
  { title: "Home", detail: "Put its cards in your order, or switch some off", href: "/home/arrange" },
  { title: "When you finish a book", detail: "A stamp, confetti or nothing", href: "/settings#appearance" },
  { title: "On your iPhone", detail: "The iPhone app adds app icons, and widgets for your Home Screen", href: APP_STORE_URL },
];

export function Walkthrough({
  byItself,
  me,
  genres: savedGenres,
  topBooks: savedTopBooks,
  theme: savedTheme,
  appWide,
  look: savedLook,
  shelfLook: savedShelfLook,
  ready,
  status,
  themeCover,
  library,
}: {
  /** Nobody asked for it: Home led here, once. */
  byItself: boolean;
  me: Me;
  genres: string[];
  topBooks: SpaceBook[];
  theme: PageTheme;
  /** "Use these colors across the app". Off: a theme picked here shows on your page only. */
  appWide: boolean;
  look: AppLook;
  shelfLook: ShelfLook;
  /** What can be saved yet: a step or choice waits for its migration. */
  ready: { cards: boolean; shelf: boolean; back: boolean; edge: boolean };
  status: string;
  /** Your theme book's cover, which the Book cover theme glows with. Without one it's your first favorite's. */
  themeCover: string | null;
  /** Your books, most recent first. */
  library: SpaceBook[];
}) {
  const router = useRouter();
  const back = useWayBack({ href: "/home", label: "Home" });
  const steps: MakeItYoursStep[] = ["genres", "books", "theme", "picture", ...(ready.shelf ? (["bookcase"] as const) : []), "more"];
  const [at, setAt] = useState(0);
  const step = steps[at];
  const [genres, setGenres] = useState(savedGenres);
  const [topBooks, setTopBooks] = useState(savedTopBooks);
  const [theme, setTheme] = useState(savedTheme);
  const [look, setLook] = useState(savedLook);
  const [shelfLook, setShelfLook] = useState(savedShelfLook);
  // Custom colors are remembered while you try presets.
  const [accentColor, setAccentColor] = useState(savedTheme.accentColor ?? DEFAULT_CUSTOM_ACCENT);
  const [backdropColor, setBackdropColor] = useState(savedTheme.backdropColor ?? DEFAULT_CUSTOM_BACKDROP);
  const lookPreview = useLookPreview(savedLook);
  const { save, flush, error } = useSaveAsPicked(ready, appWide);

  // Opening it is enough: it won't open by itself again. The cookie counts at once, so ✕ gets you
  // to Home even when the account couldn't be told.
  useEffect(() => {
    rememberMakeItYours(me.id);
    holdWhatsNew();
    void markMakeItYoursSeenAction().catch(() => undefined);
  }, [me.id]);

  // A new step starts at its title, for the eye and for a screen reader.
  const title = useRef<HTMLHeadingElement>(null);
  const go = (to: number) => {
    flush();
    setAt(to);
    requestAnimationFrame(() => {
      window.scrollTo({ top: 0 });
      title.current?.focus({ preventScroll: true });
    });
  };
  const leave = () => {
    flush();
    // Home led here, so Home is where it leads back to, and the browser's Back doesn't return.
    if (byItself) router.replace("/home");
    else router.push(back.href);
  };

  // On the shelf: your Library, or the favorites you just picked while it's still empty.
  const books = (library.length > 0 ? library : topBooks).slice(0, 4);

  const pickGenres = (next: string[]) => {
    setGenres(next);
    save({ genres: next });
  };
  const pickBooks = (next: SpaceBook[]) => {
    setTopBooks(next);
    save({ topBooks: next });
  };
  const pickTheme = (changes: Partial<PageTheme>, colors: { accent?: string; backdrop?: string } = {}) => {
    const accent = colors.accent ?? accentColor;
    const backdrop = colors.backdrop ?? backdropColor;
    setAccentColor(accent);
    setBackdropColor(backdrop);
    const next = { ...theme, ...changes };
    const whole = { ...next, accentColor: next.accent === "custom" ? accent : null, backdropColor: next.backdrop === "custom" ? backdrop : null };
    setTheme(whole);
    save({ theme: whole });
  };
  const pickMode = (mode: AppLook["theme"]) => {
    const next = { ...look, theme: mode };
    setLook(next);
    lookPreview.keep(next);
    save({ look: next });
  };
  const pickShelf = (next: ShelfLook) => {
    setShelfLook(next);
    save({ shelfLook: next });
  };

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-4">
      <section aria-labelledby="make-it-yours-step" className="glass flex flex-col gap-6 rounded-3xl p-card">
        <header className="flex items-start justify-between gap-4">
          <div className="flex min-w-0 flex-col gap-1.5">
            {byItself && at === 0 && <p className="pb-3 text-ink">{MAKE_IT_YOURS_INTRO}</p>}
            <p className="text-sm text-ink-muted">
              Make it yours, step {at + 1} of {steps.length}
            </p>
            <h1 id="make-it-yours-step" ref={title} tabIndex={-1} className="font-display text-3xl font-semibold tracking-tight text-balance text-ink sm:text-4xl">
              {WORDS[step].title}
            </h1>
            <p className="text-ink-muted">
              {step === "theme" && !appWide ? "Friends see it on your page. Your own app stays as it is: “Use these colors across the app” is off." : WORDS[step].detail}
            </p>
          </div>
          <CardCloseButton label="Close" onClick={leave} />
        </header>

        {step === "genres" && <GenreChips genres={genres} onChange={pickGenres} />}

        {step === "books" && (
          <>
            <FavoriteCovers books={topBooks} onRemove={(b) => pickBooks(topBooks.filter((x) => x.id !== b.id))} />
            {topBooks.length < TOP_BOOKS_MAX ? (
              <FavoriteBookPicker library={library} picked={topBooks} onPick={(b) => pickBooks(addFavorite(topBooks, b))} />
            ) : (
              <p className="text-sm text-ink-muted">That&apos;s all eight. Tap one to swap it out.</p>
            )}
          </>
        )}

        {step === "theme" && (
          <>
            <ModePicker value={look.theme} onChange={pickMode} />
            <PresetPicker theme={theme} accentColor={accentColor} backdropColor={backdropColor} onPick={(changes) => pickTheme(changes)} />
            {presetFor(theme) === null && (
              <div className="flex animate-settle-in flex-wrap gap-x-8 gap-y-4">
                <fieldset className="flex flex-col gap-2">
                  <legend className="pb-2 text-sm font-medium text-ink">Backdrop</legend>
                  <ColorField label="Backdrop color" value={backdropColor} onChange={(hex) => pickTheme({ backdrop: "custom" }, { backdrop: hex })} />
                </fieldset>
                <fieldset className="flex flex-col gap-2">
                  <legend className="pb-2 text-sm font-medium text-ink">Accent</legend>
                  <ColorField label="Accent color" value={accentColor} onChange={(hex) => pickTheme({ accent: "custom" }, { accent: hex })} />
                </fieldset>
              </div>
            )}
            <ThemeSample theme={theme} cover={themeCover ?? topBooks[0]?.cover_url ?? null} status={status.trim()} />
          </>
        )}

        {step === "picture" && <PictureStep me={me} />}

        {step === "bookcase" && (
          <>
            <ShelfSample shelf={shelfLook.shelf} back={ready.back ? shelfLook.back : "none"} label={sampleShelfLabel(shelfLook)} className="min-h-32 self-stretch rounded-2xl border border-line px-4 pt-5">
              {books.length > 0 ? (
                <span className="flex min-w-0 items-end gap-3">
                  {books.map((b) => (
                    <BookCover key={b.id} title={b.title} authors={b.authors} src={b.cover_url} className="w-14 min-w-0 sm:w-16" />
                  ))}
                </span>
              ) : (
                <span className="flex items-end gap-1">
                  <Spines />
                </span>
              )}
              {shelfLook.keepsakes.slice(0, 2).map((k) => (
                <KeepsakeMark key={k} keepsake={k} className="w-12" />
              ))}
            </ShelfSample>
            <ShelfStylePicker value={shelfLook} onChange={pickShelf} />
            {ready.edge && shelfLook.shelf !== "none" && <ShelfEdgePicker value={shelfLook} onChange={pickShelf} />}
            {ready.back && shelfLook.shelf !== "none" && <ShelfBackPicker value={shelfLook} onChange={pickShelf} />}
          </>
        )}

        {step === "more" && (
          <ul className="flex flex-col divide-y divide-line border-y border-line">
            {MORE.map((m) => (
              <li key={m.title}>
                <Link href={m.href} className="group flex min-h-16 items-center justify-between gap-4 py-3">
                  <span className="min-w-0">
                    <span className="block font-medium text-ink group-hover:underline">{m.title}</span>
                    <span className="block text-sm text-ink-muted">{m.detail}</span>
                  </span>
                  <svg aria-hidden viewBox="0 0 20 20" className="size-4 shrink-0 text-ink-faint" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                    <path d="M7.5 4.5 13 10l-5.5 5.5" />
                  </svg>
                </Link>
              </li>
            ))}
          </ul>
        )}
      </section>

      {/* In reach while the step scrolls, above the phone's tab bar, like Save on Customize your page. */}
      <div className="sticky bottom-[calc(max(1rem,env(safe-area-inset-bottom))+4.5rem)] z-10 flex flex-col gap-2 sm:bottom-4">
        {/* Here and not at the end of a long step, where a pick that didn't save would go unseen. */}
        {error && (
          <div className="rounded-2xl bg-surface-raised shadow-lg">
            <Alert tone="danger">{error}</Alert>
          </div>
        )}
        <div className="flex items-center justify-between gap-4 rounded-full border border-line bg-surface-raised p-1.5 shadow-lg">
          <Button variant="ghost" onClick={() => go(at - 1)} disabled={at === 0} className={cn(at === 0 && "invisible")}>
            Back
          </Button>
          <span aria-hidden className="flex gap-2">
            {steps.map((s, i) => (
              <span key={s} className={cn("h-2 rounded-full transition-[width]", i === at ? "w-5 bg-accent" : "w-2 bg-line-strong")} />
            ))}
          </span>
          <Button onClick={() => (at === steps.length - 1 ? leave() : go(at + 1))}>{at === steps.length - 1 ? "Finish" : "Next"}</Button>
        </div>
      </div>
    </div>
  );
}

/**
 * Your picture now, and the drawings. Everything opens the one picker, which has its own Save: a
 * tap here never replaces a photo by itself.
 */
function PictureStep({ me }: { me: Me }) {
  const [url, setUrl] = useState(me.picture);
  const [picking, setPicking] = useState<{ first?: ReadyPicture } | null>(null);
  return (
    <>
      <div className="flex items-center gap-4">
        <Avatar name={me.name} src={url} size="lg" outlined />
        <Button variant="secondary" className="whitespace-nowrap" onClick={() => setPicking({})}>
          {url ? "Change picture" : "Add a picture"}
        </Button>
      </div>
      <fieldset className="flex flex-col">
        <legend className="pb-3 text-sm font-medium text-ink">Ready-made pictures, in any of eight colors</legend>
        <div className="grid grid-cols-4 gap-3 sm:grid-cols-6 sm:gap-4">
          {PROFILE_PICTURES.map((picture) => {
            const pick = { picture, color: PICTURE_SHOWN_IN[picture] };
            return (
              <button key={picture} type="button" aria-label={readyPictureLabel(pick)} onClick={() => setPicking({ first: pick })} className="rounded-full transition-[scale] active:scale-[0.97]">
                <ProfilePictureMark pick={pick} decorative className="w-full" />
              </button>
            );
          })}
        </div>
      </fieldset>
      {picking && (
        <PicturePicker
          name={me.name}
          userId={me.id}
          url={url}
          first={picking.first}
          plate={me.plate}
          onClose={() => setPicking(null)}
          onSaved={(saved) => {
            setUrl(saved);
            setPicking(null);
          }}
        />
      )}
    </>
  );
}

/** A color well sends every shade you drag across: save the one you stop on. */
const SETTLE_MS = 350;

/**
 * Saves each pick as it's made, and only what changed. `flush` saves at once what's still waiting
 * (moving to another step, or leaving). A pick that didn't save stays waiting, and goes along with
 * the next one.
 */
function useSaveAsPicked(ready: { cards: boolean; back: boolean; edge: boolean }, appWide: boolean) {
  const waiting = useRef<Partial<Picks>>({});
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const [error, setError] = useState<string | null>(null);

  async function send() {
    if (timer.current) clearTimeout(timer.current);
    timer.current = null;
    const picks = waiting.current;
    if (Object.keys(picks).length === 0) return;
    waiting.current = {};
    const { genres, topBooks, theme, look, shelfLook } = picks;
    const input: PicksInput = {
      genres,
      topBooks: topBooks?.map((b) => b.id),
      theme: theme && {
        backdrop: theme.backdrop,
        accent: theme.accent,
        font: theme.font,
        accentColor: theme.accentColor,
        backdropColor: theme.backdropColor,
        cards: ready.cards ? { style: theme.cards, color: theme.cardColor } : undefined,
        appWide,
      },
      look,
      shelfLook: shelfLook && { ...shelfLook, back: ready.back ? shelfLook.back : undefined, edge: ready.edge ? shelfLook.edge : undefined },
    };
    const result = await savePicksAction(input).catch(() => ({ error: "Couldn't save that. Check your connection and pick it again." }));
    // Anything picked meanwhile is newer than what failed.
    if (result.error) waiting.current = { ...picks, ...waiting.current };
    setError(result.error ?? null);
  }

  // Leaving by a link or the browser's own Back.
  const latest = useRef(send);
  useEffect(() => {
    latest.current = send;
  });
  useEffect(() => () => void latest.current(), []);

  return {
    error,
    flush: () => void send(),
    save(picks: Partial<Picks>) {
      waiting.current = { ...waiting.current, ...picks };
      if (timer.current) clearTimeout(timer.current);
      timer.current = setTimeout(() => void send(), SETTLE_MS);
    },
  };
}
