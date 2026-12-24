"use client";

import { useEffect, useRef } from "react";
import { currentTheme, previewTheme, setTheme, type Theme } from "@/components/theme-toggle";
import { BACKDROP_STYLES, GLOW_HINT, LABELS, MODE_HINT, THEMES, backdropScale, type AppLook, type BackdropStyle } from "@/domain/settings";
import { cn } from "@/lib/cn";
import { Choice } from "./editor-parts";

/** Puts a cover glow on the app's root (the (app) layout sets the saved one). */
function showGlow(look: AppLook) {
  const root = document.querySelector<HTMLElement>("[data-backdrop]");
  if (!root) return;
  root.dataset.backdrop = look.backdrop_style;
  root.style.setProperty("--backdrop-scale", String(backdropScale(look)));
}

/**
 * Night or Paper and the cover glow show on the whole page as you pick them, and go back to
 * what you had if you leave without saving. Nothing is remembered until Save (`keep`).
 */
export function useLookPreview(saved: AppLook) {
  const kept = useRef(saved);
  // What the page was wearing before the first pick; null until there is one.
  const before = useRef<Theme | null>(null);

  useEffect(
    () => () => {
      if (!before.current) return;
      previewTheme(before.current);
      showGlow(kept.current);
    },
    [],
  );

  return {
    show(look: AppLook) {
      before.current ??= currentTheme();
      previewTheme(look.theme);
      showGlow(look);
    },
    keep(look: AppLook) {
      kept.current = look;
      before.current = look.theme;
      setTheme(look.theme);
      showGlow(look);
    },
  };
}

/** A scrap of the page in Night or Paper, in that mode's own colors whatever you're using now. */
function ModeSwatch({ mode, className }: { mode: "night" | "paper"; className?: string }) {
  return (
    <span data-theme={mode} className={cn("flex h-full flex-col justify-center gap-1.5 bg-bg px-2.5", className)}>
      <span className="h-1.5 w-3/5 rounded-full bg-ink" />
      <span className="h-1.5 w-full rounded-full bg-ink-faint" />
    </span>
  );
}

/** Night, Paper, or whatever this device is set to. */
export function ModePicker({ value, onChange }: { value: AppLook["theme"]; onChange: (theme: AppLook["theme"]) => void }) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">Night or Paper</legend>
      <div className="grid grid-cols-3 gap-2">
        {THEMES.map((t) => (
          <Choice key={t} selected={value === t} onClick={() => onChange(t)}>
            <span aria-hidden className="flex h-10 w-full overflow-hidden rounded-lg border border-line">
              {t !== "paper" && <ModeSwatch mode="night" className="flex-1" />}
              {t !== "night" && <ModeSwatch mode="paper" className="flex-1" />}
            </span>
            {LABELS.theme[t]}
          </Choice>
        ))}
      </div>
      <p className="text-sm text-ink-muted">{MODE_HINT}</p>
    </fieldset>
  );
}

/** A small screen with the glow each choice gives: over the top, along the bottom too, or none. */
function GlowSwatch({ style, strength, washes }: { style: BackdropStyle; strength: number; washes: boolean }) {
  const top = style === "calm" ? 0.45 : 0.9;
  return (
    <span aria-hidden className="relative block h-12 w-full overflow-hidden rounded-lg border border-line bg-bg">
      {(washes || style === "cover") && <span className={cn("absolute inset-0", washes ? "bg-page-wash" : "bg-page-backdrop opacity-(--theme-wash)")} />}
      {style !== "plain" && (
        <span className="absolute -top-5 left-1/2 h-9 w-4/5 -translate-x-1/2 rounded-full bg-page-accent blur-md" style={{ opacity: Math.min(1, top * strength) }} />
      )}
      {style === "cover" &&
        ["left-0", "left-1/3", "left-2/3"].map((at) => (
          <span key={at} className={cn("absolute -bottom-3 h-5 w-1/3 rounded-full bg-page-accent blur-sm", at)} style={{ opacity: Math.min(1, 0.6 * strength) }} />
        ))}
    </span>
  );
}

/**
 * How much of your books' covers glows behind your app, and how strongly. `washes`: your backdrop
 * has colors of its own, which stay whatever is picked here (the Book Worms look is all glow).
 */
export function GlowPicker({ value, washes, onChange }: { value: AppLook; washes: boolean; onChange: (changes: Partial<AppLook>) => void }) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">Cover glow</legend>
      <div className="grid grid-cols-3 gap-2">
        {BACKDROP_STYLES.map((s) => (
          <Choice key={s} selected={value.backdrop_style === s} onClick={() => onChange({ backdrop_style: s })}>
            <GlowSwatch style={s} strength={value.backdrop_intensity / 100} washes={washes} />
            {LABELS.backdrop_style[s]}
          </Choice>
        ))}
      </div>
      <p className="text-sm text-ink-muted">
        {LABELS.backdrop_style_hint[value.backdrop_style]} {GLOW_HINT}
      </p>
      {value.backdrop_style !== "plain" && (
        <label className="flex flex-col gap-2 pt-1">
          <span className="flex justify-between text-sm font-medium text-ink">
            Glow strength <span className="font-normal text-ink-muted tabular-nums">{value.backdrop_intensity}%</span>
          </span>
          <input
            type="range"
            min={0}
            max={150}
            step={10}
            value={value.backdrop_intensity}
            onChange={(e) => onChange({ backdrop_intensity: Number(e.target.value) })}
            className="w-full accent-accent"
          />
        </label>
      )}
    </fieldset>
  );
}
