"use client";

import { useState, useTransition } from "react";
import { savePublicPageAction } from "@/app/(app)/settings/actions";
import { PUBLIC_PAGE_LABEL, publicPageHint } from "@/domain/public-page";
import { cn } from "@/lib/cn";

/**
 * "Let anyone open my page": the same switch on the library card and in Settings → Privacy.
 * Off until the reader turns it on. While their reading is set to "Only me" it says the page
 * stays closed instead of what it would show.
 */
export function PublicPageSwitch({ initial, shelfVisibility }: { initial: boolean; shelfVisibility: string }) {
  const [on, setOn] = useState(initial);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const closed = shelfVisibility === "only_me";
  return (
    <div className="flex flex-col gap-1">
      <label className="flex items-start justify-between gap-4">
        <span>
          <span className="block text-sm font-medium text-ink">{PUBLIC_PAGE_LABEL}</span>
          <span className="block text-sm text-ink-muted">{publicPageHint(shelfVisibility)}</span>
        </span>
        <input
          type="checkbox"
          role="switch"
          checked={on && !closed}
          disabled={closed}
          onChange={(e) => {
            const next = e.target.checked;
            setOn(next);
            setError(null);
            startTransition(async () => {
              const result = await savePublicPageAction(next);
              if (result.error) {
                setOn(!next);
                setError(result.error);
              }
            });
          }}
          className="mt-1 size-5 shrink-0 accent-accent"
        />
      </label>
      <p aria-live="polite" className={cn("text-sm", !pending && !error && "sr-only", error ? "text-danger" : "text-ink-faint")}>
        {pending ? "Saving…" : (error ?? "")}
      </p>
    </div>
  );
}
