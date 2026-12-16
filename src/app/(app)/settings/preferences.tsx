"use client";

import { useState, useTransition, type ReactNode } from "react";
import { setTheme as applyTheme } from "@/components/theme-toggle";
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
import { saveProfanityFilterAction, saveSettingsAction } from "./actions";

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
    <p aria-live="polite" className={cn("h-5 text-sm", status !== "idle" && status !== "saved" ? "text-danger" : "text-ink-faint")}>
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

export function AppearanceSettings({ initial }: { initial: UserSettings }) {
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
        hint="People who can see your reading get a green ring on your photo while a book is open in the iPhone app."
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
      <p aria-live="polite" className={cn("h-5 text-sm", error ? "text-danger" : "text-ink-faint")}>
        {pending ? "Saving…" : (error ?? "")}
      </p>
    </div>
  );
}
