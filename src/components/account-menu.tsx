"use client";

import Link from "next/link";
import { useEffect, useId, useRef, useState } from "react";
import { Avatar } from "@/components/ui/avatar";
import { buttonClasses } from "@/components/ui/button";

const itemClass =
  "flex w-full items-center gap-3 rounded-xl px-3 py-2 text-left text-sm text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2";

/**
 * The header's account button: your photo opens your profile straight away. Settings,
 * password and sign out live in the Account menu on your profile (AccountOptionsMenu).
 * Matches the iPhone app, where the photo opens your profile in a sheet.
 */
export function AccountMenu({
  displayName,
  username,
  avatarUrl,
}: {
  displayName: string;
  username: string;
  avatarUrl: string | null;
}) {
  return (
    <Link
      href={`/people/${username}`}
      className="flex items-center rounded-full p-0.5 hover:ring-2 hover:ring-line-strong focus-visible:ring-2 focus-visible:ring-line-strong focus-visible:outline-none"
      title="Your profile"
    >
      <Avatar name={displayName} src={avatarUrl} size="sm" />
      <span className="sr-only">Your profile</span>
    </Link>
  );
}

/**
 * The gear button on your own profile: settings (profile included), password, what's new and
 * sign out. Same items as the iPhone profile's gear menu.
 */
export function AccountOptionsMenu({ email }: { email: string | null }) {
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
        className={buttonClasses({ variant: "secondary", size: "sm", className: "gap-1.5" })}
      >
        <GearIcon />
        Account
      </button>

      {open && (
        <div
          id={menuId}
          role="menu"
          aria-label="Account"
          onClick={(event) => {
            if ((event.target as HTMLElement).closest("a")) setOpen(false);
          }}
          className="glass absolute left-0 top-full z-20 mt-2 w-64 rounded-2xl p-2 shadow-lg sm:left-auto sm:right-0"
        >
          {email && <p className="truncate px-3 pt-1 pb-2 text-xs text-ink-faint">Signed in as {email}</p>}
          {/* One entry: Settings starts with your profile (name, photo, bio). */}
          <Link role="menuitem" href="/settings" className={itemClass}>
            <span className="flex flex-col">
              <span>Settings</span>
              <span className="text-xs text-ink-faint">Profile, appearance, privacy</span>
            </span>
          </Link>
          <Link role="menuitem" href="/settings#password" className={itemClass}>
            Change password
          </Link>
          <Link role="menuitem" href="/whats-new" className={itemClass}>
            What&apos;s new
          </Link>
          <Link role="menuitem" href="/settings#feedback" className={itemClass}>
            Send feedback
          </Link>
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

function GearIcon() {
  return (
    <svg aria-hidden viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <circle cx="12" cy="12" r="3" />
      <path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z" />
    </svg>
  );
}
