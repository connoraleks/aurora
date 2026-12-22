"use client";

import { useId, useState } from "react";
import { toolButton, toolButtonOn } from "@/components/ui/menu";
import { Popover } from "@/components/ui/popover";
import { cn } from "@/lib/cn";

/**
 * The bookcase's one options button: Filter (which books show) and View (how they look) as
 * two tabs of one panel. It turns cream while a filter is on. A profile with nothing to
 * filter has View alone, without tabs. Matches the iPhone Library's options sheet.
 */
export function LibraryOptions({
  on,
  filter,
  view,
}: {
  /** The filters in use, by name. */
  on: string[];
  filter?: React.ReactNode;
  view: React.ReactNode;
}) {
  // The tab you used last is the one it opens on, while you stay on the page.
  const [tab, setTab] = useState<"filter" | "view">("filter");
  const id = useId();
  const tabs = [
    { key: "filter", label: "Filter" },
    { key: "view", label: "View" },
  ] as const;
  const what = filter ? "Filter and view" : "View";
  return (
    <Popover
      closeOnSubmit={false}
      panelClassName="w-[min(20.5rem,calc(100vw-1rem))]"
      ariaLabel={on.length ? `${what}, showing ${on.join(", ")}` : what}
      buttonClassName={on.length ? toolButtonOn : toolButton}
      label={
        <svg aria-hidden viewBox="0 0 20 20" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
          <path d="M3 6.5h6M13 6.5h4M3 13.5h2M9 13.5h8" />
          <circle cx="11" cy="6.5" r="2" />
          <circle cx="7" cy="13.5" r="2" />
        </svg>
      }
    >
      {filter ? (
        <>
          <div role="tablist" aria-label={what} className="m-1.5 grid shrink-0 grid-cols-2 rounded-full bg-surface-sunken p-0.5">
            {tabs.map((t) => (
              <button
                key={t.key}
                type="button"
                role="tab"
                id={`${id}-${t.key}`}
                aria-selected={tab === t.key}
                aria-controls={`${id}-panel`}
                onClick={() => setTab(t.key)}
                className={cn(
                  "min-h-10 rounded-full text-sm font-medium transition-colors focus-visible:-outline-offset-2 sm:min-h-8",
                  tab === t.key ? "bg-line-strong text-ink" : "text-ink-muted hover:text-ink",
                )}
              >
                {t.label}
              </button>
            ))}
          </div>
          <div role="tabpanel" id={`${id}-panel`} aria-labelledby={`${id}-${tab}`} className="flex flex-col gap-0.5">
            {tab === "filter" ? filter : view}
          </div>
        </>
      ) : (
        view
      )}
    </Popover>
  );
}
