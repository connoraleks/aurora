"use client";

import Link from "next/link";
import { useState, useTransition, type ReactNode } from "react";
import { FinishMomentPlayer } from "@/components/finish-moment";
import { PublicPageSwitch } from "@/components/public-page-switch";
import { FINISH_MOMENTS, FINISH_MOMENT_HINTS, FINISH_MOMENT_LABELS, FINISH_MOMENT_SCOPE, stampDate, type FinishMoment } from "@/domain/finish-moment";
import {
  FORMATS,
  FRIEND_REQUESTS,
  ICON_SIZES,
  LABELS,
  MESSAGES_FROM,
  MESSAGES_FROM_HINT,
  PROGRESS_UNITS,
  SHELF_VISIBILITY,
  ICON_SIZE_HINT,
  WEEKLY_PICKS_HINT,
  type UserSettings,
} from "@/domain/settings";
import { cn } from "@/lib/cn";
import { saveLeagueJoinedAction } from "../friends/league/actions";
import { saveFinishMomentAction, saveProfanityFilterAction, saveSettingsAction } from "./actions";

/** Settings save as you change them; this shows "Saving…/Saved/error" next to the section. */
function useAutoSave(initial: UserSettings) {
  const [values, setValues] = useState(initial);
  const [status, setStatus] = useState<"idle" | "saved" | string>("idle");
  const [pending, startTransition] = useTransition();

  function update(changes: Partial<UserSettings>) {
    setValues((v) => ({ ...v, ...changes }));
    startTransition(async () => {
      const result = await saveSettingsAction(changes);
      setStatus(result.error ?? "saved");
    });
  }

  const indicator = (
    // Takes no room until there's something to say: an empty line here left a blank band at
    // the foot of each card.
    <p
      aria-live="polite"
      className={cn("text-sm", !pending && status === "idle" ? "sr-only" : "-mt-2", status !== "idle" && status !== "saved" ? "text-danger" : "text-ink-faint")}
    >
      {pending ? "Saving…" : status === "saved" ? "Saved" : status === "idle" ? "" : status}
    </p>
  );
  return { values, update, indicator };
}

function Choice<T extends string>({
  label,
  hint,
  value,
  options,
  labels,
  onChange,
}: {
  label: string;
  hint?: ReactNode;
  value: T;
  options: readonly T[];
  labels: Record<T, string>;
  onChange: (value: T) => void;
}) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="mb-2 text-sm font-medium text-ink">{label}</legend>
      <div role="radiogroup" aria-label={label} className="flex flex-wrap gap-2">
        {options.map((o) => (
          <button
            key={o}
            type="button"
            role="radio"
            aria-checked={value === o}
            onClick={() => onChange(o)}
            className={cn(
              "rounded-full border px-3.5 py-1.5 text-sm font-medium transition-colors",
              value === o ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:text-ink",
            )}
          >
            {labels[o]}
          </button>
        ))}
      </div>
      {hint && <p className="text-sm text-ink-muted">{hint}</p>}
    </fieldset>
  );
}

function Toggle({ label, hint, checked, onChange }: { label: string; hint: string; checked: boolean; onChange: (on: boolean) => void }) {
  return (
    <label className="flex items-start justify-between gap-4">
      <span>
        <span className="block text-sm font-medium text-ink">{label}</span>
        <span className="block text-sm text-ink-muted">{hint}</span>
      </span>
      <input type="checkbox" role="switch" checked={checked} onChange={(e) => onChange(e.target.checked)} className="mt-1 size-5 shrink-0 accent-accent" />
    </label>
  );
}

/** Today in this browser, as YYYY-MM-DD: the day a stamp would carry if you finished a book now. */
function localDay(): string {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-${String(now.getDate()).padStart(2, "0")}`;
}

/**
 * "When you finish a book": a stamp, confetti or nothing. Picking one saves it and plays it
 * once, so you see what you chose; "See it again" replays it.
 */
function FinishMomentSetting({ initial }: { initial: FinishMoment }) {
  const [value, setValue] = useState(initial);
  const [play, setPlay] = useState<{ key: number; date: string } | null>(null);
  const [status, setStatus] = useState<"idle" | "saved" | string>("idle");
  const [pending, startTransition] = useTransition();
  const show = () => setPlay((p) => ({ key: (p?.key ?? 0) + 1, date: stampDate(localDay()) }));

  return (
    <div className="flex flex-col gap-2">
      <Choice
        label="When you finish a book"
        value={value}
        options={FINISH_MOMENTS}
        labels={FINISH_MOMENT_LABELS}
        onChange={(next) => {
          setValue(next);
          if (next !== "none") show();
          startTransition(async () => {
            const result = await saveFinishMomentAction(next);
            setStatus(result.error ?? "saved");
          });
        }}
        hint={`${FINISH_MOMENT_HINTS[value]} ${FINISH_MOMENT_SCOPE}`}
      />
      <div className="flex min-h-11 items-center gap-3">
        {value !== "none" && (
          <button type="button" onClick={show} className="min-h-11 rounded-full border border-line px-4 py-2 text-sm font-medium text-ink-muted hover:text-ink">
            See it again
          </button>
        )}
        <p aria-live="polite" className={cn("text-sm", status !== "idle" && status !== "saved" ? "text-danger" : "text-ink-faint")}>
          {pending ? "Saving…" : status === "saved" ? "Saved" : status === "idle" ? "" : status}
        </p>
      </div>
      <FinishMomentPlayer play={play} style={value} date={play?.date ?? ""} />
    </div>
  );
}

/** A row that opens the page where something is chosen, with what's chosen now if there is one thing to say. */
function PageLinkRow({ href, title, value, detail, action }: { href: string; title: string; value?: string; detail: string; action: string }) {
  return (
    <Link href={href} className="group flex items-center justify-between gap-4 rounded-2xl border border-line p-4 transition-colors hover:border-line-strong">
      <span className="min-w-0">
        <span className="block text-sm font-medium text-ink">{title}</span>
        {value && <span className="block text-sm text-ink">{value}</span>}
        <span className="block pt-1 text-sm text-ink-muted">{detail}</span>
      </span>
      <span className="flex shrink-0 items-center gap-2 text-sm font-medium text-ink">
        {action}
        <svg aria-hidden viewBox="0 0 20 20" className="size-4 text-ink-faint" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <path d="M7.5 4.5 13 10l-5.5 5.5" />
        </svg>
      </span>
    </Link>
  );
}

/**
 * Your theme is picked on your page (Customize your page > Theme), Night or Paper and the cover
 * glow included. This row says what's chosen and goes there; what's left here isn't about color.
 */
export function AppearanceSettings({ initial, theme, finishMoment }: { initial: UserSettings; theme: string; finishMoment: FinishMoment }) {
  const { values, update, indicator } = useAutoSave(initial);

  return (
    <div className="flex flex-col gap-6">
      <PageLinkRow
        href="/profile/customize/theme"
        title="Theme and colors"
        value={theme}
        detail="Night or Paper, your colors, the glow and your bookcase."
        action="Change"
      />
      <PageLinkRow href="/make-it-yours" title="Make it yours" detail="A few quick picks: a theme, your picture, a bookcase, and where to find the rest." action="Open" />
      <Choice
        label="Icon size"
        value={values.icon_size}
        options={ICON_SIZES}
        labels={LABELS.icon_size}
        onChange={(icon_size) => {
          // Preview straight away; the layout picks up the saved value on the next render.
          const root = document.querySelector<HTMLElement>("[data-icon-size]");
          if (root) root.dataset.iconSize = icon_size;
          update({ icon_size });
        }}
        hint={ICON_SIZE_HINT}
      />
      <FinishMomentSetting initial={finishMoment} />
      {indicator}
    </div>
  );
}

export function ReadingSettings({ initial, filterProfanity }: { initial: UserSettings; filterProfanity: boolean }) {
  const { values, update, indicator } = useAutoSave(initial);
  const [filter, setFilter] = useState(filterProfanity);
  const [filterError, setFilterError] = useState<string | null>(null);

  return (
    <div className="flex flex-col gap-6">
      <Choice
        label="I usually read"
        value={values.default_format ?? "any"}
        options={["any", ...FORMATS] as const}
        labels={{ any: "A mix", ...LABELS.format }}
        onChange={(f) => update({ default_format: f === "any" ? null : f })}
        hint="New books in your library start in this format."
      />
      <Choice
        label="Log progress in"
        value={values.progress_unit}
        options={PROGRESS_UNITS}
        labels={LABELS.progress_unit}
        onChange={(progress_unit) => update({ progress_unit })}
        hint="For paper and ebooks. Audiobooks always use time."
      />
      <Toggle
        label="Spoiler shield on new books"
        hint="Hides club discussion past where you are. You can still turn it off per book."
        checked={values.default_spoiler_shield}
        onChange={(default_spoiler_shield) => update({ default_spoiler_shield })}
      />
      <Toggle
        label="Filter strong language"
        hint="Masks swear words in other people's comments."
        checked={filter}
        onChange={async (on) => {
          setFilter(on);
          const result = await saveProfanityFilterAction(on);
          setFilterError(result.error ?? null);
        }}
      />
      {filterError && <p className="text-sm text-danger">{filterError}</p>}
      {indicator}
    </div>
  );
}

export function PrivacySettings({ initial, publicPage }: { initial: UserSettings; /** Whether anyone can open your page. Null until that setting exists on the server. */ publicPage: boolean | null }) {
  const { values, update, indicator } = useAutoSave(initial);
  const hint =
    values.shelf_visibility === "everyone"
      ? "Anyone signed in to Book Worms can see your library, progress, goal and reviews."
      : values.shelf_visibility === "friends_and_clubs"
        ? "Friends and people in your clubs can see your library, progress, goal and reviews."
        : values.shelf_visibility === "friends"
          ? "Only friends see your library. Clubmates won't see your progress in club races."
          : "Your library and progress stay private, including from your clubs. Spoiler-safe discussion still works.";

  return (
    <div className="flex flex-col gap-6">
      <Choice
        label="Who can see my reading"
        value={values.shelf_visibility}
        options={SHELF_VISIBILITY}
        labels={LABELS.shelf_visibility}
        onChange={(shelf_visibility) => update({ shelf_visibility })}
        hint={hint}
      />
      {publicPage != null && <PublicPageSwitch initial={publicPage} shelfVisibility={values.shelf_visibility} />}
      <Choice
        label="Who can send me friend requests and club invites"
        value={values.friend_requests_from}
        options={FRIEND_REQUESTS}
        labels={LABELS.friend_requests_from}
        onChange={(friend_requests_from) => update({ friend_requests_from })}
      />
      <Choice
        label="Who can message me"
        value={values.messages_from}
        options={MESSAGES_FROM}
        labels={LABELS.messages_from}
        onChange={(messages_from) => update({ messages_from })}
        hint={MESSAGES_FROM_HINT}
      />
      <Toggle
        label="Show when I'm reading"
        hint="People who can see your reading get a green ring on your picture while you read in the app or just after you log, and see when you were last active."
        checked={values.show_reading_now}
        onChange={(show_reading_now) => update({ show_reading_now })}
      />
      <Toggle
        label="Picked for you each week"
        hint={WEEKLY_PICKS_HINT}
        checked={values.weekly_picks}
        onChange={(weekly_picks) => update({ weekly_picks })}
      />
      <p className="text-sm text-ink-muted">Your name, username, photo and bio are visible to people signed in to Book Worms. If you let anyone open your page, people without an account see your name, username and photo too.</p>
      {indicator}
    </div>
  );
}

/** The weekly friend league is opt in: one switch, here and on the league page. */
export function LeagueSetting({ initial }: { initial: boolean }) {
  const [joined, setJoined] = useState(initial);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  return (
    <div className="flex flex-col gap-2">
      <Toggle
        label="Join the weekly friend league"
        hint="Friends who have joined see your pages, days read and finishes for the week, and you see theirs. If your reading is set to Only me, they won't see you."
        checked={joined}
        onChange={(on) => {
          setJoined(on);
          setError(null);
          startTransition(async () => {
            const result = await saveLeagueJoinedAction(on);
            if (result.error) {
              setJoined(!on);
              setError(result.error);
            }
          });
        }}
      />
      <p aria-live="polite" className={cn("text-sm", !pending && !error && "sr-only", error ? "text-danger" : "text-ink-faint")}>
        {pending ? "Saving…" : (error ?? "")}
      </p>
    </div>
  );
}
