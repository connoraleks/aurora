"use client";

import { useEffect, useRef } from "react";
import { Button } from "@/components/ui/button";

/**
 * Back on the invite page after signing in: submit the join form at once (the person already
 * tapped Join before signing in). The button stays visible, spinning, and works on its own if
 * script hasn't loaded.
 */
export function AutoJoin({ clubName, label = "Join club" }: { clubName: string; label?: string }) {
  const marker = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    marker.current?.closest("form")?.requestSubmit();
  }, []);
  return (
    <div className="flex flex-col gap-3">
      <span ref={marker} role="status" className="text-sm text-ink-muted">
        Joining {clubName}…
      </span>
      <Button type="submit" size="lg" className="w-full">
        {label}
      </Button>
    </div>
  );
}
