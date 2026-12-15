"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition, type ReactNode } from "react";
import { clearCheersAction } from "@/app/(app)/home/actions";

/**
 * Home's cheers with a ✕ to put them away. Clearing hides them on the website and the iPhone
 * app and marks the cheer notifications read; cheers that come later show up again.
 */
export function ClearableCheers({ children }: { children: ReactNode }) {
  const router = useRouter();
  const [cleared, setCleared] = useState(false);
  const [, start] = useTransition();
  if (cleared) return null;
  return (
    <div className="flex items-start gap-1">
      <div className="min-w-0 flex-1">{children}</div>
      <button
        type="button"
        aria-label="Clear cheers"
        title="Clear cheers"
        onClick={() => {
          setCleared(true);
          start(async () => {
            const ok = await clearCheersAction();
            if (!ok) setCleared(false);
            router.refresh();
          });
        }}
        className="-mt-1.5 grid size-8 shrink-0 place-items-center rounded-full text-ink-faint hover:bg-surface-sunken hover:text-ink focus-visible:outline-2 focus-visible:outline-accent"
      >
        <svg
          aria-hidden
          viewBox="0 0 16 16"
          className="size-3.5"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.8"
          strokeLinecap="round"
        >
          <path d="M4 4l8 8M12 4l-8 8" />
        </svg>
      </button>
    </div>
  );
}
