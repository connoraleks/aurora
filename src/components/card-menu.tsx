"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { themeRoot } from "@/components/ui/theme-root";
import { useMenuKeys } from "@/components/ui/use-menu-keys";
import { cn } from "@/lib/cn";

const PANEL_WIDTH = 248;

/**
 * The ⋯ menu on a suggestion card. Cards sit in sideways-scrolling rows that clip anything
 * absolutely placed, so the panel is drawn over the page (a portal, on the themed layer) next to the button.
 * Opens on click, or on right-click anywhere on the card (`contextTarget`). Closes on
 * Escape, a click outside, scrolling, or soon after a form inside submits. The arrow keys move
 * between its items (`role="menuitem"`).
 */
export function CardMenu({
  label,
  className,
  children,
}: {
  label: string;
  className?: string;
  children: React.ReactNode;
}) {
  const [at, setAt] = useState<{ x: number; y: number } | null>(null);
  // The themed layer the card is on, so the panel keeps your colors (ui/theme-root.ts).
  const [layer, setLayer] = useState<HTMLElement | null>(null);
  const button = useRef<HTMLButtonElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const id = useId();
  useMenuKeys(panel, !!at);

  const openAt = (x: number, y: number) => {
    setLayer(themeRoot(button.current));
    setAt({ x, y });
  };
  const openFromButton = () => {
    const r = button.current?.getBoundingClientRect();
    if (r) openAt(r.right, r.bottom + 6);
  };

  // Right-click on the card opens the same menu where the pointer is.
  useEffect(() => {
    const card = button.current?.closest("article");
    if (!card) return;
    function onContext(event: MouseEvent) {
      event.preventDefault();
      openAt(event.clientX, event.clientY);
    }
    card.addEventListener("contextmenu", onContext);
    return () => card.removeEventListener("contextmenu", onContext);
  }, []);

  useEffect(() => {
    if (!at) return;
    const close = () => setAt(null);
    function onPointer(event: PointerEvent) {
      const t = event.target as Node;
      if (!panel.current?.contains(t) && !button.current?.contains(t)) close();
    }
    function onKey(event: KeyboardEvent) {
      if (event.key === "Escape") {
        close();
        button.current?.focus();
      }
    }
    // The page scrolling moves the card away; the panel scrolling its own items does not.
    function onScroll(event: Event) {
      if (!panel.current?.contains(event.target as Node)) close();
    }
    document.addEventListener("pointerdown", onPointer);
    document.addEventListener("keydown", onKey);
    window.addEventListener("scroll", onScroll, { capture: true, passive: true });
    window.addEventListener("resize", close);
    return () => {
      document.removeEventListener("pointerdown", onPointer);
      document.removeEventListener("keydown", onKey);
      window.removeEventListener("scroll", onScroll, { capture: true });
      window.removeEventListener("resize", close);
    };
  }, [at]);

  // Keep the panel on screen: measured once it's drawn, then placed.
  useLayoutEffect(() => {
    const el = panel.current;
    if (!at || !el) return;
    const h = el.offsetHeight;
    const left = Math.max(8, Math.min(at.x - PANEL_WIDTH, window.innerWidth - PANEL_WIDTH - 8));
    const top = at.y + h + 8 > window.innerHeight ? Math.max(8, at.y - h - 12) : at.y;
    el.style.left = `${left}px`;
    el.style.top = `${top}px`;
  }, [at]);

  return (
    <>
      <button
        ref={button}
        type="button"
        aria-haspopup="menu"
        aria-expanded={!!at}
        aria-controls={at ? id : undefined}
        aria-label={label}
        onClick={() => (at ? setAt(null) : openFromButton())}
        className={cn(
          "grid size-8 place-items-center rounded-full bg-bg/70 text-ink ring-1 ring-white/25 backdrop-blur-sm transition-colors hover:bg-bg/90",
          className,
        )}
      >
        <span aria-hidden="true" className="text-base leading-none">
          ⋯
        </span>
      </button>
      {at &&
        layer &&
        createPortal(
          <div
            ref={panel}
            id={id}
            role="menu"
            onSubmit={() => setTimeout(() => setAt(null), 400)}
            onClick={(event) => {
              if ((event.target as HTMLElement).closest("a")) setAt(null);
            }}
            style={{ left: -9999, top: -9999, width: PANEL_WIDTH }}
            className="glass fixed z-50 flex max-h-[70dvh] flex-col gap-0.5 overflow-y-auto rounded-2xl bg-surface-raised p-1.5 shadow-xl animate-pop-in"
          >
            {children}
          </div>,
          layer,
        )}
    </>
  );
}
