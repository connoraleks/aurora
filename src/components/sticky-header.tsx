"use client";

import { useEffect, useState, type ReactNode } from "react";

/**
 * The top bar. At the top of a page it stays clear so the backdrop shows through; once the
 * page scrolls it turns to frosted glass, so text sliding underneath never shows through the
 * wordmark (it used to overlap card titles on the wider layouts). It lies over everything on the
 * page, whose own marks and ⋯ buttons go up to z-20, and under menus, notes and dialogs (z-40 on).
 */
export function StickyHeader({ children }: { children: ReactNode }) {
  const [scrolled, setScrolled] = useState(false);
  useEffect(() => {
    const update = () => setScrolled(window.scrollY > 4);
    update();
    window.addEventListener("scroll", update, { passive: true });
    return () => window.removeEventListener("scroll", update);
  }, []);
  return (
    <header
      data-scrolled={scrolled}
      className="sticky top-0 z-30 transition-[background-color,backdrop-filter] duration-200 data-[scrolled=true]:bg-bg/70 data-[scrolled=true]:backdrop-blur-xl"
    >
      {children}
    </header>
  );
}
