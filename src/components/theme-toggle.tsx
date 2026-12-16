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

export function setTheme(theme: Theme) {
  document.documentElement.dataset.theme = theme;
  try {
    localStorage.setItem(KEY, theme);
  } catch {}
  listeners.forEach((fn) => fn());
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

const NEXT: Record<Theme, Theme> = { night: "paper", paper: "system", system: "night" };

/** One small button for the header: Night → Paper → Match device. */
export function ThemeCycleButton({ onChange }: { onChange?: (theme: Theme) => void }) {
  const theme = useSyncExternalStore(subscribe, read, () => "night" as Theme);
  return (
    <button
      type="button"
      onClick={() => {
        setTheme(NEXT[theme]);
        onChange?.(NEXT[theme]);
      }}
      // A little smaller than the bell and gear beside it, at either icon size.
      className="grid size-[calc(var(--icon-target)-0.25rem)] place-items-center rounded-full text-ink-muted hover:bg-surface-sunken hover:text-ink"
      title={`Theme: ${LABELS[theme]} (switch to ${LABELS[NEXT[theme]]})`}
      aria-label={`Theme: ${LABELS[theme]}. Switch to ${LABELS[NEXT[theme]]}`}
    >
      <svg
        viewBox="0 0 24 24"
        className="size-[calc(var(--icon-glyph)-2px)]"
        fill="none"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
        aria-hidden
      >
        {theme === "night" ? (
          <path d="M20 14.5A8 8 0 0 1 9.5 4 8 8 0 1 0 20 14.5z" />
        ) : theme === "paper" ? (
          <>
            <circle cx="12" cy="12" r="4" />
            <path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" />
          </>
        ) : (
          <>
            <rect x="3" y="4" width="18" height="12" rx="2" />
            <path d="M8 20h8M12 16v4" />
          </>
        )}
      </svg>
    </button>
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
