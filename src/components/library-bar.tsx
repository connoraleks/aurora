"use client";

import { useRouter } from "next/navigation";
import { useRef, useState } from "react";
import { flushSync } from "react-dom";
import { toolButton } from "@/components/ui/menu";
import { cn } from "@/lib/cn";

/**
 * The line over a bookcase: the open shelf's name, then search and the options button
 * (`children`). Search is a button that opens into a box in the name's place, so the line
 * stays one line; windows with room for both keep the box open. Give it the query as its
 * `key`, so clearing the search anywhere closes the box.
 */
export function LibraryBar({
  name,
  search,
  children,
}: {
  name: React.ReactNode;
  search?: {
    query: string;
    /** The page the search goes to. */
    action: string;
    placeholder: string;
    /** What else the address carries (shelf, filters, view); empty ones are left out. */
    keep: Record<string, string | null | undefined>;
    /** The same page without the search. */
    closeHref: string;
  };
  children: React.ReactNode;
}) {
  const router = useRouter();
  const [open, setOpen] = useState(!!search?.query);
  const box = useRef<HTMLInputElement>(null);
  const opener = useRef<HTMLButtonElement>(null);
  function close() {
    setOpen(false);
    if (search?.query) router.push(search.closeHref, { scroll: false });
    else requestAnimationFrame(() => opener.current?.focus());
  }
  return (
    <>
      <div className={cn("mr-auto min-w-0", open && "hidden lg:block")}>{name}</div>
      {search && (
        <>
          <form action={search.action} role="search" className={cn("relative min-w-0 flex-1 lg:block lg:max-w-64", !open && "hidden")}>
            {Object.entries(search.keep).map(([key, value]) => value && <input key={key} type="hidden" name={key} value={value} />)}
            <input
              ref={box}
              type="search"
              name="q"
              defaultValue={search.query}
              placeholder={search.placeholder}
              aria-label={search.placeholder}
              enterKeyHint="search"
              onKeyDown={(e) => {
                if (e.key !== "Escape") return;
                e.preventDefault();
                close();
              }}
              className="h-10 w-full min-w-0 rounded-full border border-line bg-surface-sunken pr-4 pl-10 text-base text-ellipsis text-ink placeholder:text-ellipsis placeholder:text-ink-faint hover:border-line-strong focus:border-focus lg:h-9 lg:text-sm [&::-webkit-search-cancel-button]:hidden"
            />
            {/* Return searches; the magnifier says what the box is for and can be pressed too. */}
            <button type="submit" aria-label="Search" className="absolute inset-y-0 left-0 grid w-10 place-items-center text-ink-faint hover:text-ink">
              <SearchIcon className="size-4" />
            </button>
          </form>
          {open ? (
            <button type="button" aria-label="Close search" onClick={close} className={cn(toolButton, !search.query && "lg:hidden")}>
              <svg aria-hidden viewBox="0 0 20 20" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
                <path d="m5.5 5.5 9 9M14.5 5.5l-9 9" />
              </svg>
            </button>
          ) : (
            <button
              ref={opener}
              type="button"
              aria-label={search.placeholder}
              onClick={() => {
                // Drawn before this tap ends: Safari only brings up the keyboard for a focus inside it.
                flushSync(() => setOpen(true));
                box.current?.focus();
              }}
              className={cn(toolButton, "lg:hidden")}
            >
              <SearchIcon className="size-5" />
            </button>
          )}
        </>
      )}
      {children}
    </>
  );
}

function SearchIcon({ className }: { className: string }) {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className={className} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
      <circle cx="9" cy="9" r="5.5" />
      <path d="m13.5 13.5 3.5 3.5" />
    </svg>
  );
}
