"use client";

import { useRef } from "react";

/** Held this long, a finger opens the menu (as a long press does on iPhone). */
const HOLD_MS = 450;

/** On the element a hold menu belongs to: no link preview or text selection under a held finger (touch screens). */
export const holdMenuClass = "[-webkit-touch-callout:none] [@media(hover:none)]:select-none";

/**
 * The ways into a floating menu that need no button, for the element it belongs to (a cover,
 * a row, a tile): a right-click, and on a touch screen holding a finger on it, as on iPhone.
 * The finger lifting after a hold isn't a tap on what's underneath. Spread the result on the
 * element and give it `holdMenuClass`; mark the menu's own ⋯ button `data-menu-button`.
 */
export function useHoldMenu(openAt: (x: number, y: number) => void) {
  const hold = useRef<{ timer: number | null; x: number; y: number; fired: boolean; lifted: number }>({
    timer: null,
    x: 0,
    y: 0,
    fired: false,
    lifted: 0,
  });
  const end = () => {
    if (hold.current.timer != null) window.clearTimeout(hold.current.timer);
    hold.current.timer = null;
  };
  /** The finger came off: after a hold, note when, to tell its own click from a later tap. */
  const lift = () => {
    end();
    if (hold.current.fired) hold.current.lifted = Date.now();
  };
  return {
    onContextMenu(event: React.MouseEvent) {
      event.preventDefault();
      // A long press the browser reports itself (Android): the lift mustn't open what's under it.
      if (hold.current.timer != null) hold.current.fired = true;
      end();
      openAt(event.clientX, event.clientY);
    },
    onPointerDown(event: React.PointerEvent) {
      if (event.pointerType !== "touch" || (event.target as Element).closest("[role=menu], [data-menu-button]")) return;
      end();
      const at = { x: event.clientX, y: event.clientY };
      hold.current = {
        ...at,
        fired: false,
        lifted: 0,
        timer: window.setTimeout(() => {
          hold.current.timer = null;
          hold.current.fired = true;
          openAt(at.x, at.y);
        }, HOLD_MS),
      };
    },
    onPointerMove(event: React.PointerEvent) {
      // A scroll or a drag, not a hold.
      if (hold.current.timer != null && Math.hypot(event.clientX - hold.current.x, event.clientY - hold.current.y) > 10) end();
    },
    onPointerUp: lift,
    onPointerCancel: lift,
    onClickCapture(event: React.MouseEvent) {
      if (!hold.current.fired) return;
      // Only the click the lift itself makes, which can land on the cover or, where the menu
      // opened under the finger, on one of its items. A tap after that is a real one.
      const fromLift = hold.current.lifted === 0 || Date.now() - hold.current.lifted < 400;
      hold.current.fired = false;
      hold.current.lifted = 0;
      if (!fromLift) return;
      event.preventDefault();
      event.stopPropagation();
    },
  };
}
