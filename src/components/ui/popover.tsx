"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { themeRoot } from "@/components/ui/theme-root";
import { useMenuKeys } from "@/components/ui/use-menu-keys";
import { cn } from "@/lib/cn";

/**
 * A button that opens a small panel under it: the book page's ••• menu and its status
 * chip, and Discover's Filter. The panel's contents are server-rendered forms passed as children. Closes on
 * Escape, a click outside, or (for menus of one-tap actions) after a form inside submits.
 *
 * `floating` draws the panel over the whole page (on its themed layer, so it keeps your colors)
 * instead of inside the card it opens from, for
 * a menu that sits in a glass card: a card clips what hangs out of it (the profile header) and
 * the next card paints over it (a list of notes). A floating panel also closes when the page
 * scrolls, since it no longer travels with its button.
 */
export function Popover({
  label,
  ariaLabel,
  buttonClassName,
  align = "right",
  closeOnSubmit = true,
  panelClassName,
  floating = false,
  menu = false,
  children,
}: {
  label: React.ReactNode;
  ariaLabel?: string;
  buttonClassName?: string;
  align?: "left" | "right";
  closeOnSubmit?: boolean;
  /** Overrides the panel's width and layout, such as a wider panel of chips. */
  panelClassName?: string;
  floating?: boolean;
  /** The panel is a list of `role="menuitem"` rows and nothing else, so it says `role="menu"`. */
  menu?: boolean;
  children: React.ReactNode;
}) {
  const [open, setOpen] = useState(false);
  // Where a floating panel is drawn: the themed layer its button is on, found as it opens.
  const [layer, setLayer] = useState<HTMLElement | null>(null);
  const root = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const panelId = useId();
  // Panels of menu items (Arrange) also answer the arrow keys.
  useMenuKeys(panel, open);

  useEffect(() => {
    if (!open) return;
    function onPointer(event: PointerEvent) {
      const target = event.target as Node;
      if (!root.current?.contains(target) && !panel.current?.contains(target)) setOpen(false);
    }
    function onKey(event: KeyboardEvent) {
      if (event.key === "Escape") {
        setOpen(false);
        button.current?.focus();
      }
    }
    // A phone's keyboard moves and resizes the page as it comes up for a search box in the panel.
    const typing = () => document.activeElement instanceof HTMLInputElement && !!panel.current?.contains(document.activeElement);
    // The page scrolling carries the button away; the panel scrolling its own rows does not.
    function onScroll(event: Event) {
      if (!panel.current?.contains(event.target as Node) && !typing()) setOpen(false);
    }
    const close = () => {
      if (!typing()) setOpen(false);
    };
    document.addEventListener("pointerdown", onPointer);
    document.addEventListener("keydown", onKey);
    if (floating) {
      window.addEventListener("scroll", onScroll, { capture: true, passive: true });
      window.addEventListener("resize", close);
    }
    return () => {
      document.removeEventListener("pointerdown", onPointer);
      document.removeEventListener("keydown", onKey);
      window.removeEventListener("scroll", onScroll, { capture: true });
      window.removeEventListener("resize", close);
    };
  }, [open, floating]);

  // A panel under its button slides back inside the window when the button sits too close to the
  // other side for it to fit (the Library's Filter on a phone hung off the left edge).
  useLayoutEffect(() => {
    const el = panel.current;
    if (!open || floating || !el) return;
    function keepInside() {
      if (!el) return;
      el.style.translate = "none";
      const r = el.getBoundingClientRect();
      const room = document.documentElement.clientWidth;
      const left = Math.max(8, Math.min(r.left, room - r.width - 8));
      if (Math.abs(left - r.left) > 0.5) el.style.translate = `${left - r.left}px 0`;
    }
    keepInside();
    window.addEventListener("resize", keepInside);
    return () => window.removeEventListener("resize", keepInside);
  }, [open, floating, align]);

  // A floating panel is placed once it's drawn and measured: under its button, on the side
  // asked for, moved back inside the window, and above the button when there's no room below.
  useLayoutEffect(() => {
    const el = panel.current;
    const r = button.current?.getBoundingClientRect();
    if (!open || !floating || !el || !r) return;
    const w = el.offsetWidth;
    const h = el.offsetHeight;
    const wanted = align === "right" ? r.right - w : r.left;
    const left = Math.max(8, Math.min(wanted, window.innerWidth - w - 8));
    el.style.left = `${left}px`;
    const below = r.bottom + 8 + h + 8 <= window.innerHeight;
    // Above its button it's held at its foot, so a list a search makes shorter stays beside it.
    const above = !below && r.top - h - 8 >= 8;
    el.style.top = below ? `${r.bottom + 8}px` : above ? "auto" : "8px";
    el.style.bottom = above ? `${window.innerHeight - r.top + 8}px` : "auto";
  }, [open, floating, align]);

  const panelProps = {
    ref: panel,
    id: panelId,
    role: menu ? "menu" : undefined,
    onSubmit: closeOnSubmit ? () => setTimeout(() => setOpen(false), 400) : undefined,
    // A link inside (a filter chip) navigates in place, so close as it's followed. So does a
    // row that acts on the page itself (`data-menu-close`: Edit, Report).
    onClick: (event: React.MouseEvent) => {
      if ((event.target as HTMLElement).closest("a, [data-menu-close]")) setOpen(false);
    },
  };
  const panelLook = "glass flex max-h-[70dvh] flex-col gap-0.5 overflow-y-auto rounded-2xl bg-surface-raised p-1.5 shadow-xl animate-pop-in";

  return (
    <div ref={root} className="relative">
      <button
        ref={button}
        type="button"
        aria-haspopup={menu ? "menu" : "true"}
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        aria-label={ariaLabel}
        onClick={(event) => {
          if (floating) setLayer(themeRoot(event.currentTarget));
          setOpen((v) => !v);
        }}
        className={buttonClassName}
      >
        {label}
      </button>
      {open && !floating && (
        <div
          {...panelProps}
          className={cn(panelLook, "absolute top-full z-40 mt-2", align === "right" ? "right-0" : "left-0", panelClassName ?? "w-[272px]")}
        >
          {children}
        </div>
      )}
      {open &&
        floating &&
        layer &&
        createPortal(
          <div {...panelProps} style={{ left: -9999, top: -9999 }} className={cn(panelLook, "fixed z-50", panelClassName ?? "w-[272px]")}>
            {children}
          </div>,
          layer,
        )}
    </div>
  );
}
