"use client";

import { useEffect, useRef } from "react";
import { Button } from "@/components/ui/button";

/**
 * "Unfriend Maya?" with the button that does it and a way out: one more tap before something
 * that's hard to take back. Takes the keyboard's focus as it opens, so a screen reader reads the
 * question. The caller shows it in place of (or under) the button that asked.
 */
export function AskFirst({
  question,
  detail,
  confirmLabel,
  danger = false,
  action,
  fields,
  onCancel,
}: {
  question: string;
  detail?: string;
  confirmLabel: string;
  danger?: boolean;
  action: (formData: FormData) => void | Promise<void>;
  /** The hidden inputs the action reads. */
  fields: Record<string, string>;
  onCancel: () => void;
}) {
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => box.current?.focus(), []);
  return (
    <div
      ref={box}
      tabIndex={-1}
      role="alertdialog"
      aria-label={question}
      onKeyDown={(e) => e.key === "Escape" && onCancel()}
      className="flex basis-full flex-col gap-3 rounded-xl border border-line bg-surface-sunken p-4"
    >
      <p className="text-sm text-ink-muted">
        <span className="font-medium text-ink">{question}</span>
        {detail && ` ${detail}`}
      </p>
      <form action={action} className="flex flex-wrap items-center gap-2">
        {Object.entries(fields).map(([name, value]) => (
          <input key={name} type="hidden" name={name} value={value} />
        ))}
        <Button type="submit" size="sm" variant={danger ? "danger" : "primary"}>
          {confirmLabel}
        </Button>
        <Button size="sm" variant="ghost" onClick={onCancel}>
          Cancel
        </Button>
      </form>
    </div>
  );
}
