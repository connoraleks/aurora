"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useRef } from "react";
import { cn } from "@/lib/cn";
import { opensElsewhere, scrollToTop } from "@/lib/scroll-to-top";

export function SearchIcon({ className }: { className?: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" className={className}>
      <circle cx="11" cy="11" r="7" />
      <path d="m20 20-3.5-3.5" />
    </svg>
  );
}

/**
 * Search in the header on every page (the iPhone app's Search tab). Wide screens get a box
 * you can type in straight away (or press "/"); narrower ones a magnifier. Hidden on the
 * Search page itself, which has its own big box.
 */
export function HeaderSearch() {
  const pathname = usePathname();
  const router = useRouter();
  const input = useRef<HTMLInputElement>(null);
  const onSearch = pathname === "/search";

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "/" || e.metaKey || e.ctrlKey || e.altKey) return;
      const t = e.target as HTMLElement | null;
      if (t && (t.isContentEditable || /^(input|textarea|select)$/i.test(t.tagName))) return;
      e.preventDefault();
      if (input.current && input.current.offsetParent) input.current.focus();
      else router.push("/search");
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [router]);

  if (onSearch) return null;
  return (
    <>
      <form action="/search" role="search" className="relative hidden items-center lg:flex">
        {/* Above the box: its glass blur would otherwise paint over the icon. */}
        <SearchIcon className="pointer-events-none absolute left-3 z-10 size-4 text-ink-faint" />
        <input
          ref={input}
          type="search"
          name="q"
          placeholder="Search"
          aria-label="Search books, authors, comics, people and clubs"
          autoComplete="off"
          enterKeyHint="search"
          className="glass h-9 w-52 rounded-full border border-field-edge pr-3 pl-9 text-sm text-ink placeholder:text-ink-faint"
        />
      </form>
      <Link
        href="/search"
        aria-label="Search"
        className="hidden size-(--icon-target) place-items-center rounded-full text-ink-muted transition-colors hover:text-ink sm:grid lg:hidden"
      >
        <SearchIcon className="size-(--icon-glyph)" />
      </Link>
    </>
  );
}

/**
 * Phones: a round Search button beside the tab bar, apart from the four tabs, the way the
 * iPhone app's Search tab sits on its own at the end of the bar.
 */
export function MobileSearchButton() {
  const pathname = usePathname();
  const active = pathname === "/search";
  return (
    <Link
      href="/search"
      aria-label="Search"
      onClick={(e) => {
        // Already on Search: to the top, then ready to type, as on the iPhone app.
        if (!active || opensElsewhere(e)) return;
        e.preventDefault();
        if (window.scrollY > 0) scrollToTop();
        else document.querySelector<HTMLInputElement>('main input[type="search"]')?.focus();
      }}
      aria-current={active ? "page" : undefined}
      className={cn(
        "glass grid size-[52px] shrink-0 place-items-center rounded-full shadow-md transition-colors",
        active ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
      )}
    >
      <SearchIcon className="size-5" />
    </Link>
  );
}
