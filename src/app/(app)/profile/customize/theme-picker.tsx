"use client";

import { useId, useState, type CSSProperties } from "react";
import { themeClasses, themeStyle } from "@/components/profile-space";
import { buttonClasses } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { Input } from "@/components/ui/field";
import { PRESETS, customBackdropCss, halfTypedColor, normalizeHex, presetFor, washStops } from "@/domain/app-theme";
import type { PageTheme } from "@/domain/profile-space";
import { storedCoverSrc } from "@/domain/stored-covers";
import { cn } from "@/lib/cn";
import { Choice } from "./editor-parts";

/** The parts of the Theme step that the Make it yours walkthrough shows too. */

/**
 * A color well plus its hex, for a custom accent or backdrop. Null is no color yet: the code is
 * empty, and the well opens on `start`.
 */
export function ColorField({ label, value, start, onChange }: { label: string; onChange: (hex: string) => void } & ({ value: string; start?: undefined } | { value: string | null; start: string })) {
  const code = value ?? "";
  const noteId = useId();
  const [text, setText] = useState(code);
  const [shown, setShown] = useState(code);
  // What was typed when it wasn't a whole code: the color stays as it was, and the field says so.
  const [halfTyped, setHalfTyped] = useState<string | null>(null);
  if (code !== shown) {
    setShown(code);
    setText(code);
    setHalfTyped(null);
  }
  return (
    <div className="flex flex-col gap-1.5">
      <div className="flex items-center gap-2">
        <input
          type="color"
          value={value ?? start}
          onChange={(e) => onChange(e.target.value)}
          aria-label={label}
          className={cn("size-11 shrink-0 cursor-pointer rounded-xl border border-line bg-transparent p-1", value == null && "opacity-40")}
        />
        <Input
          value={text}
          maxLength={7}
          placeholder={value == null ? start : undefined}
          onChange={(e) => {
            setText(e.target.value);
            setHalfTyped(null);
            const hex = normalizeHex(e.target.value);
            if (hex) onChange(hex);
          }}
          onBlur={() => {
            const typed = text.trim();
            if (normalizeHex(typed) || typed === code) return;
            setText(code);
            if (typed) setHalfTyped(typed);
          }}
          aria-label={`${label}, as a hex code`}
          aria-describedby={halfTyped ? noteId : undefined}
          className="w-28 font-mono"
          spellCheck={false}
        />
      </div>
      {halfTyped && <ErrorText id={noteId}>{halfTypedColor(halfTyped)}</ErrorText>}
    </div>
  );
}

/** How a page looks in a theme: its backdrop with your theme book's glow, its heading font, and a card with a button and a link. */
export function ThemeSample({ theme, cover, status }: { theme: PageTheme; cover: string | null; status: string }) {
  return (
    <div className={cn("relative isolate overflow-hidden rounded-2xl border border-line p-5", themeClasses(theme))} style={themeStyle(theme)}>
      {(theme.backdrop !== "cover" || !cover) && (
        <div aria-hidden className={cn("absolute inset-0 -z-10", washStops(theme) ? "bg-page-wash" : "bg-page-backdrop opacity-(--theme-wash)")} />
      )}
      {theme.backdrop !== "glow" && cover && (
        // The cover glow, as CoverBackdrop draws it: the cover's hue over your color, as strong as you set it.
        // eslint-disable-next-line @next/next/no-img-element -- a blurred wash of a catalog cover
        <img
          src={storedCoverSrc(cover)}
          alt=""
          aria-hidden
          className="absolute inset-0 -z-10 size-full scale-125 object-cover blur-2xl saturate-150"
          style={{ mixBlendMode: "var(--cover-blend, normal)" as CSSProperties["mixBlendMode"], opacity: "calc(0.6 * var(--backdrop-scale, 1) * var(--calm-cover-on-color, var(--calm-cover, 1)))" }}
        />
      )}
      <p className="font-page text-2xl font-semibold text-ink">How your page looks</p>
      <div className="glass mt-3 flex flex-col gap-3 rounded-2xl p-4">
        <p className="flex items-center gap-2 text-sm italic text-ink">
          <span aria-hidden className="bg-page-accent size-2.5 rounded-full" />
          {status || "Your status line"}
        </p>
        <p className="text-sm text-ink-muted">Small text on a card</p>
        <div className="flex flex-wrap items-center gap-3">
          <span className={buttonClasses({ size: "sm" })}>A button</span>
          <span className="text-sm font-semibold text-accent underline underline-offset-2">A link</span>
        </div>
      </div>
    </div>
  );
}

/** The ready-made themes and "Your own", which wears the two colors remembered from before. */
export function PresetPicker({
  theme,
  accentColor,
  backdropColor,
  onPick,
}: {
  theme: PageTheme;
  accentColor: string;
  backdropColor: string;
  onPick: (changes: Partial<Pick<PageTheme, "backdrop" | "accent" | "font">>) => void;
}) {
  const preset = presetFor(theme);
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">Ready-made themes</legend>
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
        {PRESETS.map((p) => (
          <Choice key={p.id} selected={preset === p.id} onClick={() => onPick(p.theme)}>
            <span aria-hidden className={cn("bg-page-backdrop relative h-10 w-full rounded-lg", `page-backdrop-${p.theme.backdrop}`)}>
              <span className={cn("bg-page-accent absolute right-1.5 bottom-1.5 size-4 rounded-full ring-2 ring-surface", `page-accent-${p.theme.accent}`)} />
            </span>
            {p.label}
          </Choice>
        ))}
        <Choice selected={preset === null} onClick={() => onPick({ accent: "custom", backdrop: "custom" })}>
          <span aria-hidden className="relative h-10 w-full rounded-lg" style={{ backgroundImage: customBackdropCss(backdropColor) }}>
            <span className="absolute right-1.5 bottom-1.5 size-4 rounded-full ring-2 ring-surface" style={{ backgroundColor: accentColor }} />
          </span>
          Your own
        </Choice>
      </div>
    </fieldset>
  );
}
