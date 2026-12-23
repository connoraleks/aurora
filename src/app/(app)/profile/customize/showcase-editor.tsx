"use client";

import Link from "next/link";
import { useState } from "react";
import { Stars } from "@/components/star-rating";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { moveBook } from "@/domain/profile-space";
import {
  FAVORITES_MAX,
  FAVORITE_NAME_MAX,
  PANEL_HINTS,
  PANEL_LABELS,
  PROMPTS,
  PROMPTS_MAX,
  PROMPT_ANSWER_MAX,
  cleanNames,
  promptLabel,
  reviewExcerpt,
  shelfCount,
  suggestNames,
  type PagePanels,
  type PanelKey,
  type PromptAnswer,
  type PromptKey,
} from "@/domain/profile-showcase";
import { MAX_GENRES, SUGGESTED_GENRES, parseGenres } from "@/domain/settings";
import { cn } from "@/lib/cn";
import type { MyPage } from "@/lib/profile-space";
import { LibraryPicker, Part, Section } from "./editor-parts";

const chip = "rounded-full border px-3 py-1 text-sm transition-colors";
const chipOn = "border-transparent bg-primary text-primary-ink";
const chipOff = "border-line text-ink-muted hover:text-ink";

/** Names you type (authors, series), shown as chips, with ones from your library a tap away. */
function NameChips({
  title,
  names,
  onChange,
  from,
  placeholder,
}: {
  title: string;
  names: string[];
  onChange: (next: string[]) => void;
  /** Every name of this kind across your library, repeats included. */
  from: string[];
  placeholder: string;
}) {
  const [draft, setDraft] = useState("");
  const full = names.length >= FAVORITES_MAX;
  const suggestions = full ? [] : suggestNames(from, names, 6);
  const add = (name: string) => onChange(cleanNames([...names, name]));
  const addDraft = () => {
    if (draft.trim()) add(draft);
    setDraft("");
  };
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">
        {title} <span className="font-normal text-ink-faint tabular-nums">{names.length}/{FAVORITES_MAX}</span>
      </legend>
      {names.length > 0 && (
        <ul className="flex flex-wrap gap-2">
          {names.map((name) => (
            <li key={name}>
              <button type="button" onClick={() => onChange(names.filter((n) => n !== name))} aria-label={`${name}, remove`} className={cn(chip, chipOn)}>
                {name} <span aria-hidden>×</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      {full ? (
        <p className="text-sm text-ink-muted">That&apos;s all five. Remove one to add another.</p>
      ) : (
        <div className="flex gap-2">
          <Input
            value={draft}
            maxLength={FAVORITE_NAME_MAX}
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                e.preventDefault();
                addDraft();
              }
            }}
            placeholder={placeholder}
            aria-label={`Add to ${title.toLowerCase()}`}
          />
          <Button type="button" variant="secondary" onClick={addDraft}>
            Add
          </Button>
        </div>
      )}
      {suggestions.length > 0 && (
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-xs text-ink-faint">From your library</span>
          {suggestions.map((name) => (
            <button key={name} type="button" onClick={() => add(name)} aria-label={`${name}, add`} className={cn(chip, chipOff)}>
              <span aria-hidden>+ </span>
              {name}
            </button>
          ))}
        </div>
      )}
    </fieldset>
  );
}

/** The same picker as Settings, Profile: suggested genres to tap, plus your own. */
function GenreChips({ genres, onChange }: { genres: string[]; onChange: (next: string[]) => void }) {
  const [draft, setDraft] = useState("");
  const has = (g: string) => genres.some((x) => x.toLowerCase() === g.toLowerCase());
  const toggle = (g: string) => onChange(has(g) ? genres.filter((x) => x.toLowerCase() !== g.toLowerCase()) : parseGenres([...genres, g]));
  const extra = genres.filter((g) => !SUGGESTED_GENRES.some((s) => s.toLowerCase() === g.toLowerCase()));
  const addDraft = () => {
    if (draft.trim()) onChange(parseGenres([...genres, draft]));
    setDraft("");
  };
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">
        Genres <span className="font-normal text-ink-faint tabular-nums">{genres.length}/{MAX_GENRES}</span>
      </legend>
      <div className="flex flex-wrap gap-2">
        {[...SUGGESTED_GENRES, ...extra].map((g) => (
          <button key={g} type="button" aria-pressed={has(g)} onClick={() => toggle(g)} className={cn(chip, has(g) ? chipOn : chipOff)}>
            {g}
          </button>
        ))}
      </div>
      <div className="flex gap-2">
        <Input
          value={draft}
          maxLength={32}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter") {
              e.preventDefault();
              addDraft();
            }
          }}
          placeholder="Add your own (cozy fantasy, manga…)"
          aria-label="Add a genre"
        />
        <Button type="button" variant="secondary" onClick={addDraft}>
          Add
        </Button>
      </div>
    </fieldset>
  );
}

export function FavoritesSection({
  page,
  authors,
  series,
  genres,
  onAuthors,
  onSeries,
  onGenres,
}: {
  page: MyPage;
  authors: string[];
  series: string[];
  genres: string[];
  onAuthors: (next: string[]) => void;
  onSeries: (next: string[]) => void;
  onGenres: (next: string[]) => void;
}) {
  return (
    <Section id="favorites" title="Favorites" value={authors.length + series.length + genres.length > 0 ? `${authors.length + series.length + genres.length} picked` : "None"} hint="The authors, series and genres you love. Anyone who can see your profile sees these, like your bio.">
      <NameChips title="Authors" names={authors} onChange={onAuthors} from={page.authorNames} placeholder="Add an author" />
      <NameChips title="Series" names={series} onChange={onSeries} from={page.seriesNames} placeholder="Add a series" />
      <GenreChips genres={genres} onChange={onGenres} />
    </Section>
  );
}

export function PromptsSection({ prompts, onChange }: { prompts: PromptAnswer[]; onChange: (next: PromptAnswer[]) => void }) {
  const chosen = new Set<PromptKey>(prompts.map((p) => p.key));
  return (
    <Section
      id="questions"
      title="Questions"
      value={prompts.length > 0 ? `${prompts.length} answered` : "None"}
      hint={`Pick up to ${PROMPTS_MAX} and answer each in a line. Anyone who can see your profile sees your answers.`}
    >
      {prompts.length > 0 && (
        <ul className="flex flex-col gap-3">
          {prompts.map((p) => (
            <li key={p.key} className="flex flex-col gap-1.5">
              <div className="flex items-center justify-between gap-3">
                <label htmlFor={`prompt-${p.key}`} className="text-sm font-medium text-ink">
                  {promptLabel(p.key)}
                </label>
                <Button
                  type="button"
                  size="sm"
                  variant="ghost"
                  onClick={() => onChange(prompts.filter((x) => x.key !== p.key))}
                  aria-label={`Remove: ${promptLabel(p.key)}`}
                >
                  Remove
                </Button>
              </div>
              <Input
                id={`prompt-${p.key}`}
                value={p.answer}
                maxLength={PROMPT_ANSWER_MAX}
                onChange={(e) => onChange(prompts.map((x) => (x.key === p.key ? { ...x, answer: e.target.value } : x)))}
                placeholder="Your answer"
              />
            </li>
          ))}
        </ul>
      )}
      {prompts.length < PROMPTS_MAX ? (
        <fieldset className="flex flex-col gap-2">
          <legend className="pb-2 text-sm font-medium text-ink">{prompts.length ? "Add another" : "Pick a question"}</legend>
          <div className="flex flex-wrap gap-2">
            {PROMPTS.filter((q) => !chosen.has(q.key)).map((q) => (
              <button key={q.key} type="button" onClick={() => onChange([...prompts, { key: q.key, answer: "" }])} className={cn(chip, chipOff)}>
                {q.label}
              </button>
            ))}
          </div>
        </fieldset>
      ) : (
        <p className="text-sm text-ink-muted">That&apos;s all three. Remove one to swap it out.</p>
      )}
    </Section>
  );
}

/** A review and a shelf to show on your page, in one step. */
export function FeaturedSection({
  page,
  reviewId,
  onReview,
  shelfId,
  onShelf,
}: {
  page: MyPage;
  reviewId: string;
  onReview: (reviewId: string) => void;
  shelfId: string;
  onShelf: (shelfId: string) => void;
}) {
  const shown = [page.reviewed.find((r) => r.entryId === reviewId)?.title, page.shelves.find((s) => s.id === shelfId)?.name].filter(Boolean);
  return (
    <Section id="featured" title="Featured" value={shown.join(", ") || "None"}>
      <FeaturedReview page={page} reviewId={reviewId} onChange={onReview} />
      <FeaturedShelf page={page} shelfId={shelfId} onChange={onShelf} />
    </Section>
  );
}

function FeaturedReview({ page, reviewId, onChange }: { page: MyPage; reviewId: string; onChange: (reviewId: string) => void }) {
  const picked = page.reviewed.find((r) => r.entryId === reviewId);
  return (
    <Part id="featured-review" title="Featured review" hint="One review you're proud of, shown on your page. People who can see your library see it.">
      {picked ? (
        <div className="flex items-start gap-4">
          <BookCover title={picked.title} authors={picked.authors} src={picked.cover_url} className="w-16" />
          <div className="flex min-w-0 flex-1 flex-col gap-1.5">
            <p className="font-medium text-ink">{picked.title}</p>
            {picked.rating != null && <Stars rating={picked.rating} />}
            <p className="line-clamp-3 text-sm text-ink-muted">{reviewExcerpt(picked.review, 240).text}</p>
            <div>
              <Button type="button" size="sm" variant="ghost" onClick={() => onChange("")}>
                Remove
              </Button>
            </div>
          </div>
        </div>
      ) : (
        <LibraryPicker
          library={page.reviewed}
          exclude={new Set()}
          onPick={(b) => onChange(page.reviewed.find((r) => r.id === b.id)?.entryId ?? "")}
          label="Search your reviews"
          placeholder="Search your reviews"
          action="Feature"
          empty="Write a review on any book's page and you can feature it here."
        />
      )}
    </Part>
  );
}

function FeaturedShelf({ page, shelfId, onChange }: { page: MyPage; shelfId: string; onChange: (shelfId: string) => void }) {
  return (
    <Part id="featured-shelf" title="Featured shelf" hint="One of your shelves, covers out, on your page. People who can see your library see it.">
      {page.shelves.length === 0 ? (
        <p className="text-sm text-ink-muted">
          Make a shelf in your{" "}
          <Link href="/shelf" className="font-medium text-ink underline-offset-2 hover:underline">
            Library
          </Link>{" "}
          and you can feature it here.
        </p>
      ) : (
        <div className="flex flex-wrap gap-2">
          {page.shelves.map((s) => (
            <button
              key={s.id}
              type="button"
              aria-pressed={shelfId === s.id}
              onClick={() => onChange(shelfId === s.id ? "" : s.id)}
              className={cn(chip, shelfId === s.id ? chipOn : chipOff)}
            >
              {s.name} <span className="tabular-nums opacity-80">· {shelfCount(s.count)}</span>
            </button>
          ))}
        </div>
      )}
    </Part>
  );
}

export function ArrangeSection({ panels, onChange }: { panels: PagePanels; onChange: (next: PagePanels) => void }) {
  const hidden = (k: PanelKey) => panels.hidden.includes(k);
  const toggle = (k: PanelKey) => onChange({ ...panels, hidden: hidden(k) ? panels.hidden.filter((h) => h !== k) : [...panels.hidden, k] });
  const move = (from: number, to: number) => onChange({ ...panels, order: moveBook(panels.order, from, to) });
  return (
    <Section
      id="arrange"
      title="Arrange your page"
      value={`${panels.order.length - panels.hidden.filter((k) => panels.order.includes(k)).length} of ${panels.order.length} showing`}
      hint="Move the panels into your order and hide the ones you don't want. Hiding only tidies your page: who can see your library is still in Settings, Privacy."
    >
      <ol className="flex flex-col gap-1">
        {panels.order.map((k, i) => (
          <li key={k} className="flex items-center gap-2 rounded-xl border border-line px-3 py-2">
            <span className="w-5 shrink-0 text-right text-sm font-semibold text-ink-muted tabular-nums">{i + 1}</span>
            <span className={cn("min-w-0 flex-1", hidden(k) && "opacity-60")}>
              <span className="block text-sm font-medium text-ink">{PANEL_LABELS[k]}</span>
              <span className="block truncate text-xs text-ink-muted">{hidden(k) ? "Hidden from your page" : PANEL_HINTS[k]}</span>
            </span>
            <Button type="button" size="sm" variant="ghost" disabled={i === 0} onClick={() => move(i, i - 1)} aria-label={`Move ${PANEL_LABELS[k]} up`}>
              ↑
            </Button>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              disabled={i === panels.order.length - 1}
              onClick={() => move(i, i + 1)}
              aria-label={`Move ${PANEL_LABELS[k]} down`}
            >
              ↓
            </Button>
            <input
              type="checkbox"
              role="switch"
              checked={!hidden(k)}
              onChange={() => toggle(k)}
              aria-label={`Show ${PANEL_LABELS[k]}`}
              className="size-5 shrink-0 accent-accent"
            />
          </li>
        ))}
      </ol>
    </Section>
  );
}
