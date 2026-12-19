"use client";

import { useState, useTransition, type ReactNode } from "react";
import { FinishMomentPlayer } from "@/components/finish-moment";
import { setTheme as applyTheme } from "@/components/theme-toggle";
import { FINISH_MOMENTS, FINISH_MOMENT_HINTS, FINISH_MOMENT_LABELS, FINISH_MOMENT_SCOPE, stampDate, type FinishMoment } from "@/domain/finish-moment";
import {
  BACKDROP_STYLES,
  FORMATS,
  FRIEND_REQUESTS,
  ICON_SIZES,
  LABELS,
  PROGRESS_UNITS,
  SHELF_VISIBILITY,
  ICON_SIZE_HINT,
  THEMES,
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

export function AppearanceSettings({ initial, finishMoment }: { initial: UserSettings; finishMoment: FinishMoment }) {
  const { values, update, indicator } = useAutoSave(initial);
  const [intensity, setIntensity] = useState(initial.backdrop_intensity);

  function setBackdrop(changes: Partial<UserSettings>) {
    // Preview straight away; the layout picks up the saved value on the next render.
    const root = document.querySelector<HTMLElement>("[data-backdrop]");
    const style = changes.backdrop_style ?? values.backdrop_style;
    const level = changes.backdrop_intensity ?? values.backdrop_intensity;
    if (root) {
      root.dataset.backdrop = style;
      root.style.setProperty("--backdrop-scale", String(style === "plain" ? 0 : level / 100));
    }
    update(changes);
  }

  return (
    <div className="flex flex-col gap-6">
      <Choice
        label="Theme"
        value={values.theme}
        options={THEMES}
        labels={LABELS.theme}
        onChange={(theme) => {
          applyTheme(theme);
          update({ theme });
        }}
        hint="Saved to your account, so the website and the iPhone app match."
      />
      <Choice
        label="Background"
        value={values.backdrop_style}
        options={BACKDROP_STYLES}
        labels={LABELS.backdrop_style}
        onChange={(backdrop_style) => setBackdrop({ backdrop_style })}
        hint={LABELS.backdrop_style_hint[values.backdrop_style]}
      />
      {values.backdrop_style !== "plain" && (
        <label className="flex flex-col gap-2">
          <span className="flex justify-between text-sm font-medium text-ink">
            Glow strength <span className="font-normal text-ink-faint tabular-nums">{intensity}%</span>
          </span>
          <input
            type="range"
            min={0}
            max={150}
            step={10}
            value={intensity}
            onChange={(e) => {
              const v = Number(e.target.value);
              setIntensity(v);
              const root = document.querySelector<HTMLElement>("[data-backdrop]");
              root?.style.setProperty("--backdrop-scale", String(v / 100));
            }}
            onPointerUp={() => setBackdrop({ backdrop_intensity: intensity })}
            onKeyUp={() => setBackdrop({ backdrop_intensity: intensity })}
            className="w-full accent-accent"
          />
        </label>
      )}
      <Choice
        label="Icon size"
        value={values.icon_size}
        options={ICON_SIZES}
        labels={LABELS.icon_size}
        onChange={(icon_size) => {
          // Preview straight away, like the background.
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

export function PrivacySettings({ initial }: { initial: UserSettings }) {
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
      <Choice
        label="Who can send me friend requests and club invites"
        value={values.friend_requests_from}
        options={FRIEND_REQUESTS}
        labels={LABELS.friend_requests_from}
        onChange={(friend_requests_from) => update({ friend_requests_from })}
      />
      <Toggle
        label="Show when I'm reading"
        hint="People who can see your reading get a green ring on your photo while you read in the app or just after you log, and see when you were last active."
        checked={values.show_reading_now}
        onChange={(show_reading_now) => update({ show_reading_now })}
      />
      <Toggle
        label="Picked for you each week"
        hint={WEEKLY_PICKS_HINT}
        checked={values.weekly_picks}
        onChange={(weekly_picks) => update({ weekly_picks })}
      />
      <p className="text-sm text-ink-muted">Your name, username, photo and bio are visible to people signed in to Book Worms.</p>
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
