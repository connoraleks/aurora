"use client";

import { useEffect, useSyncExternalStore } from "react";
import { cn } from "@/lib/cn";

export type Theme = "night" | "paper" | "system";
const THEMES: Theme[] = ["night", "paper", "system"];
const LABELS: Record<Theme, string> = { night: "Night", paper: "Paper", system: "Match device" };
const KEY = "aurora-theme";

/** Runs in <head> before paint so the saved theme never flashes. */
export const THEME_SCRIPT = `try{var t=localStorage.getItem("${KEY}");if(t==="paper"||t==="system")document.documentElement.dataset.theme=t}catch(e){}`;

const listeners = new Set<() => void>();
function subscribe(fn: () => void) {
  listeners.add(fn);
  return () => listeners.delete(fn);
}
const read = (): Theme => (document.documentElement.dataset.theme as Theme) ?? "night";

/** What this page is wearing now. */
export const currentTheme = read;

/** Shows a theme without remembering it: Customize your page tries it on before you save. */
export function previewTheme(theme: Theme) {
  document.documentElement.dataset.theme = theme;
  listeners.forEach((fn) => fn());
}

export function setTheme(theme: Theme) {
  previewTheme(theme);
  try {
    localStorage.setItem(KEY, theme);
  } catch {}
}

/** Night / Paper / Match device. `onChange` lets signed-in pages save the choice to the account. */
export function ThemeToggle({ className, onChange }: { className?: string; onChange?: (theme: Theme) => void }) {
  const theme = useSyncExternalStore(subscribe, read, () => "night" as Theme);
  return (
    <div role="radiogroup" aria-label="Theme" className={cn("glass inline-flex rounded-full p-1 text-sm", className)}>
      {THEMES.map((t) => (
        <button
          key={t}
          type="button"
          role="radio"
          aria-checked={theme === t}
          onClick={() => {
            setTheme(t);
            onChange?.(t);
          }}
          className={cn(
            "rounded-full px-3 py-1.5 font-medium transition-colors",
            theme === t ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
          )}
        >
          {LABELS[t]}
        </button>
      ))}
    </div>
  );
}

/**
 * Applies the theme saved to the account (so a change on the phone follows you to the laptop).
 * Only when the account has one saved: otherwise this browser's own choice stands.
 */
export function AccountThemeSync({ theme }: { theme: Theme | null }) {
  useEffect(() => {
    if (theme && theme !== read()) setTheme(theme);
  }, [theme]);
  return null;
}
