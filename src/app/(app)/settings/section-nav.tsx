"use client";

import { useEffect, useRef, useState } from "react";
import { cn } from "@/lib/cn";

/** Where a section counts as "the one you're in": under the top bar and these chips. */
const READING_LINE = 80 + 56 + 32;

/**
 * Settings' jump chips. They stay under the top bar while the page scrolls (Settings is eight
 * screens long on a phone, and they used to scroll away with the first one), and the chip for
 * the section you're in is marked and kept in view.
 */
export function SectionNav({ sections }: { sections: readonly (readonly [id: string, label: string])[] }) {
  const [active, setActive] = useState<string>(sections[0][0]);
  const [stuck, setStuck] = useState(false);
  const nav = useRef<HTMLElement>(null);
  const list = useRef<HTMLUListElement>(null);

  useEffect(() => {
    const update = () => {
      let current = sections[0][0];
      for (const [id] of sections) {
        const el = document.getElementById(id);
        if (el && el.getBoundingClientRect().top <= READING_LINE) current = id;
      }
      // The last sections are short: at the very bottom the last one is where you are.
      if (window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4) current = sections[sections.length - 1][0];
      setActive(current);
      setStuck((nav.current?.getBoundingClientRect().top ?? Infinity) <= 81);
    };
    update();
    window.addEventListener("scroll", update, { passive: true });
    window.addEventListener("resize", update);
    return () => {
      window.removeEventListener("scroll", update);
      window.removeEventListener("resize", update);
    };
  }, [sections]);

  // Slide the row sideways so the marked chip is never off its edge.
  useEffect(() => {
    const row = list.current?.parentElement;
    const chip = list.current?.querySelector<HTMLElement>(`[data-section="${active}"]`);
    if (!row || !chip) return;
    const left = chip.offsetLeft - 20;
    const right = chip.offsetLeft + chip.offsetWidth + 20;
    if (left < row.scrollLeft) row.scrollTo({ left });
    else if (right > row.scrollLeft + row.clientWidth) row.scrollTo({ left: right - row.clientWidth });
  }, [active]);

  return (
    <nav
      ref={nav}
      aria-label="Settings sections"
      data-stuck={stuck}
      className="sticky top-20 z-[9] -mx-5 -mt-[1.375rem] -mb-1.5 transition-[background-color] duration-200 data-[stuck=true]:bg-bg/70 data-[stuck=true]:backdrop-blur-xl sm:data-[stuck=true]:rounded-b-2xl"
    >
      <div className="relative overflow-x-auto px-5 py-2 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
        <ul ref={list} className="flex gap-2 text-sm">
          {sections.map(([id, label]) => (
            <li key={id}>
              <a
                href={`#${id}`}
                data-section={id}
                aria-current={active === id ? "location" : undefined}
                className={cn(
                  "block rounded-full px-3.5 py-1.5 whitespace-nowrap transition-colors",
                  active === id ? "bg-primary font-medium text-primary-ink" : "glass text-ink-muted hover:text-ink",
                )}
              >
                {label}
              </a>
            </li>
          ))}
        </ul>
      </div>
    </nav>
  );
}
