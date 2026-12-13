"use client";

import Link from "next/link";
import { useEffect, useId, useRef, useState } from "react";
import { Avatar } from "@/components/ui/avatar";

const itemClass =
  "flex w-full items-center gap-3 rounded-xl px-3 py-2 text-left text-sm text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:outline-none";

/**
 * The header's account button: your photo opens a small menu. Its top row (your photo and
 * name) opens your profile; below it are settings, password and sign out (your bookcase keeps its own Shelf tab). Matches the iPhone app's
 * account sheet.
 */
export function AccountMenu({
  displayName,
  username,
  avatarUrl,
  email,
}: {
  displayName: string;
  username: string;
  avatarUrl: string | null;
  email: string | null;
}) {
  const [open, setOpen] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const menuId = useId();

  useEffect(() => {
    if (!open) return;
    function onPointer(event: PointerEvent) {
      if (!root.current?.contains(event.target as Node)) setOpen(false);
    }
    function onKey(event: KeyboardEvent) {
      if (event.key === "Escape") {
        setOpen(false);
        button.current?.focus();
      }
    }
    document.addEventListener("pointerdown", onPointer);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("pointerdown", onPointer);
      document.removeEventListener("keydown", onKey);
    };
  }, [open]);

  return (
    <div ref={root} className="relative">
      <button
        ref={button}
        type="button"
        onClick={() => setOpen((o) => !o)}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        className="flex items-center rounded-full p-0.5 hover:ring-2 hover:ring-line-strong focus-visible:ring-2 focus-visible:ring-line-strong focus-visible:outline-none"
        title="Account"
      >
        <Avatar name={displayName} src={avatarUrl} size="sm" />
        <span className="sr-only">Account</span>
      </button>

      {open && (
        <div
          id={menuId}
          role="menu"
          aria-label="Account"
          // Close once a link is followed (the header stays mounted across pages).
          onClick={(event) => {
            if ((event.target as HTMLElement).closest("a")) setOpen(false);
          }}
          className="glass absolute right-0 top-full z-20 mt-2 w-64 rounded-2xl p-2 shadow-lg"
        >
          <Link
            role="menuitem"
            href={`/people/${username}`}
            className="mb-1 flex items-center gap-3 rounded-xl px-3 py-2.5 hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:outline-none"
          >
            <Avatar name={displayName} src={avatarUrl} size="md" />
            <span className="min-w-0 flex-1">
              <span className="block truncate font-medium text-ink">{displayName}</span>
              <span className="block truncate text-xs text-ink-muted">{email ?? `@${username}`}</span>
              <span className="block text-xs font-medium text-accent">View profile</span>
            </span>
            <span aria-hidden className="text-ink-faint">›</span>
          </Link>
          <div className="border-t border-line pt-1">
            <Link role="menuitem" href="/settings" className={itemClass}>
              Settings
            </Link>
            <Link role="menuitem" href="/settings#password" className={itemClass}>
              Change password
            </Link>
            <Link role="menuitem" href="/whats-new" className={itemClass}>
              What&apos;s new
            </Link>
          </div>
          <form action="/auth/sign-out" method="post" className="mt-1 border-t border-line pt-1">
            <button role="menuitem" type="submit" className={itemClass}>
              Sign out
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
