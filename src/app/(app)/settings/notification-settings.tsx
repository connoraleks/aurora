"use client";

import { useState, useTransition } from "react";
import { saveNotifyPrefsAction } from "@/app/(app)/notifications/actions";
import { CATEGORY_LABELS, EMAILED_CATEGORIES, NOTIFY_CATEGORIES, type NotifyChannel, type NotifyPrefs } from "@/domain/notifications";
import { cn } from "@/lib/cn";

/** "Notify me about": one row per kind, a switch for iPhone push and one for email. */
export function NotificationSettings({ initial, email }: { initial: NotifyPrefs; email: string | null }) {
  const [prefs, setPrefs] = useState(initial);
  const [status, setStatus] = useState<string | null>(null);
  const [pending, start] = useTransition();

  function toggle(category: (typeof NOTIFY_CATEGORIES)[number], channel: NotifyChannel, on: boolean) {
    const next = { ...prefs, [category]: { ...prefs[category], [channel]: on } };
    setPrefs(next);
    start(async () => {
      const result = await saveNotifyPrefsAction(next);
      setStatus(result.error ?? "Saved");
    });
  }

  return (
    <div className="flex flex-col gap-4">
      <p className="text-sm text-ink-muted">
        Everything shows in Book Worms (the bell, and New for you on Home). Choose what also reaches your iPhone and{" "}
        {email ? <span className="text-ink">{email}</span> : "your email"}. Club posts never include anything past where you are.
      </p>
      <table className="w-full text-sm">
        <thead>
          <tr className="text-left text-xs text-ink-faint">
            <th className="pb-2 font-medium">Notify me about</th>
            <th className="w-16 pb-2 text-center font-medium">iPhone</th>
            <th className="w-16 pb-2 text-center font-medium">Email</th>
          </tr>
        </thead>
        <tbody>
          {NOTIFY_CATEGORIES.map((category) => (
            <tr key={category} className="border-t border-line">
              <td className="py-3 pr-3">
                <span className="block font-medium text-ink">{CATEGORY_LABELS[category].label}</span>
                <span className="block text-ink-muted">{CATEGORY_LABELS[category].hint}</span>
              </td>
              {(["push", "email"] as const).map((channel) => (
                <td key={channel} className="py-3 text-center align-top">
                  {channel === "email" && !EMAILED_CATEGORIES.includes(category) ? (
                    <span className="text-ink-faint">
                      <span aria-hidden>–</span>
                      <span className="sr-only">Never emailed</span>
                    </span>
                  ) : (
                    // The label is the 44px tap area around the 20px box.
                    <label className="-mt-2 -mb-3 inline-grid size-11 cursor-pointer place-items-center">
                      <input
                        type="checkbox"
                        role="switch"
                        aria-label={`${CATEGORY_LABELS[category].label}: ${channel === "push" ? "iPhone" : "email"}`}
                        checked={prefs[category][channel]}
                        onChange={(e) => toggle(category, channel, e.target.checked)}
                        className="size-5 accent-accent"
                      />
                    </label>
                  )}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
      <p aria-live="polite" className={cn("text-sm", !pending && !status && "sr-only", status && status !== "Saved" ? "text-danger" : "text-ink-faint")}>
        {pending ? "Saving…" : status}
      </p>
    </div>
  );
}
