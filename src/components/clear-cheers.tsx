"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition, type ReactNode } from "react";
import { clearCheersAction } from "@/app/(app)/home/actions";
import { CardCloseButton } from "@/components/ui/card-close";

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
      <CardCloseButton
        label="Clear cheers"
        onClick={() => {
          setCleared(true);
          start(async () => {
            const ok = await clearCheersAction();
            if (!ok) setCleared(false);
            router.refresh();
          });
        }}
      />
    </div>
  );
}
