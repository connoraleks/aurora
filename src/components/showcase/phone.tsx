import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

/**
 * A drawn iPhone for the signed-out showcase. Everything inside is concept art built from the
 * app's own tokens and components, so it restyles with the theme and never goes stale as a
 * screenshot would. The screen is hidden from assistive tech; `label` describes it instead.
 */
export function Phone({
  label,
  children,
  className,
  screenClassName,
  time = "9:41",
}: {
  label: string;
  children: ReactNode;
  className?: string;
  screenClassName?: string;
  time?: string;
}) {
  return (
    <div
      role="img"
      aria-label={label}
      className={cn(
        "relative w-[16.5rem] shrink-0 rounded-[2.75rem] border border-line-strong bg-surface-raised p-2 shadow-md sm:w-[18rem]",
        className,
      )}
    >
      <div
        aria-hidden
        className={cn("relative flex aspect-[9/19.5] flex-col overflow-hidden rounded-[2.25rem] bg-bg text-left", screenClassName)}
      >
        <div className="relative z-10 flex items-center justify-between px-6 pt-3 pb-1 text-[11px] font-semibold text-ink">
          <span>{time}</span>
          <span className="absolute top-2.5 left-1/2 h-5 w-[4.5rem] -translate-x-1/2 rounded-full bg-primary-ink ring-1 ring-line" />
          <span className="flex items-center gap-1">
            <span className="flex items-end gap-[2px]">
              {[4, 6, 8, 10].map((h) => (
                <span key={h} className="w-[3px] rounded-sm bg-ink" style={{ height: h }} />
              ))}
            </span>
            <span className="ml-1 h-[9px] w-[18px] rounded-[3px] border border-ink-muted p-[1px]">
              <span className="block h-full w-3/4 rounded-[1px] bg-ink" />
            </span>
          </span>
        </div>
        {children}
      </div>
    </div>
  );
}

/** The app's bottom tab bar, as drawn on the phone mockups. */
export function TabBar({ active }: { active: "Home" | "Library" | "Clubs" | "Friends" }) {
  const tabs = ["Home", "Library", "Clubs", "Friends"] as const;
  return (
    <div className="mt-auto flex justify-around border-t border-line bg-surface px-2 pt-2 pb-5 text-[9px] font-medium">
      {tabs.map((t) => (
        <span key={t} className={cn("flex flex-col items-center gap-1", t === active ? "text-ink" : "text-ink-faint")}>
          <span className={cn("size-4 rounded-md", t === active ? "bg-primary" : "bg-line-strong")} />
          {t}
        </span>
      ))}
    </div>
  );
}
