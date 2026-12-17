"use client";

import Link from "next/link";
import { useMemo, useState } from "react";
import { BookCover } from "@/components/ui/book-cover";
import { Input } from "@/components/ui/field";
import type { SpaceBook } from "@/domain/profile-space";

/** One titled card of the Customize your page screen. */
export function Section({ id, title, hint, children }: { id: string; title: string; hint: string; children: React.ReactNode }) {
  return (
    <section id={id} aria-labelledby={`${id}-title`} className="glass flex scroll-mt-24 flex-col gap-4 rounded-[28px] p-5 sm:p-6">
      <div className="flex flex-col gap-1">
        <h2 id={`${id}-title`} className="font-display text-xl font-semibold tracking-tight text-ink">
          {title}
        </h2>
        <p className="text-sm text-ink-muted">{hint}</p>
      </div>
      {children}
    </section>
  );
}

/** Books from your library, filtered as you type, to add to the Top 8 or pick as theme book. */
export function LibraryPicker({
  library,
  exclude,
  onPick,
  label,
  action = "Add",
  placeholder = "Search your library",
  empty,
}: {
  library: SpaceBook[];
  exclude: Set<string>;
  onPick: (b: SpaceBook) => void;
  label: string;
  /** The word on each row's button. */
  action?: string;
  placeholder?: string;
  /** What to say when there's nothing to pick from (default: add books to your Library). */
  empty?: React.ReactNode;
}) {
  const [q, setQ] = useState("");
  const shown = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return library
      .filter((b) => !exclude.has(b.id))
      .filter((b) => !needle || b.title.toLowerCase().includes(needle) || b.authors.some((a) => a.toLowerCase().includes(needle)))
      .slice(0, 12);
  }, [library, exclude, q]);
  if (library.length === 0) {
    if (empty) return <p className="text-sm text-ink-muted">{empty}</p>;
    return (
      <p className="text-sm text-ink-muted">
        Books you add to your <Link href="/shelf" className="font-medium text-ink underline-offset-2 hover:underline">Library</Link> show up here to pick from.
      </p>
    );
  }
  return (
    <div className="flex flex-col gap-2">
      <Input value={q} onChange={(e) => setQ(e.target.value)} placeholder={placeholder} aria-label={label} />
      <ul className="flex flex-col gap-1">
        {shown.map((b) => (
          <li key={b.id}>
            <button type="button" onClick={() => onPick(b)} className="flex min-h-11 w-full items-center gap-3 rounded-xl px-2 py-1.5 text-left hover:bg-surface-sunken">
              <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-8" />
              <span className="min-w-0 flex-1">
                <span className="block truncate text-sm font-medium text-ink">{b.title}</span>
                {b.authors.length > 0 && <span className="block truncate text-xs text-ink-muted">{b.authors.join(", ")}</span>}
              </span>
              <span className="text-sm font-medium text-ink">{action}</span>
            </button>
          </li>
        ))}
        {shown.length === 0 && <li className="px-2 text-sm text-ink-muted">No matches.</li>}
      </ul>
    </div>
  );
}

