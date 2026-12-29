"use client";

import { useRef, type PointerEvent } from "react";

/** How far a finger goes for the times to be all the way in (3.5rem, as in globals.css). */
const REACH = 56;
/** A finger that has gone this far has decided: sideways is ours, up and down scrolls. */
const SLOP = 10;

/** How much of the times shows, 0 to 1, for a finger that has moved this far sideways: only leftward. */
export const pulled = (dx: number): number => Math.min(1, Math.max(0, (-dx - SLOP) / REACH));

/** Whether a finger that has moved this far is swiping left, scrolling, or hasn't decided. */
export function swipeKind(dx: number, dy: number): "times" | "scroll" | null {
  if (Math.hypot(dx, dy) < SLOP) return null;
  return dx < 0 && Math.abs(dx) > Math.abs(dy) * 1.5 ? "times" : "scroll";
}

/**
 * Swiping a chat left shows when each message was sent, for as long as you hold it, as in the
 * iPhone app. Handlers for the scroller; the moving itself is CSS (`--pull`), so nothing is
 * drawn again. A message's menu says its time too, for a mouse and for the keyboard.
 */
export function useSwipeForTimes() {
  const finger = useRef<{ id: number; x: number; y: number; swiping: boolean } | null>(null);
  const end = (e: PointerEvent<HTMLElement>) => {
    if (e.pointerId !== finger.current?.id) return;
    finger.current = null;
    delete e.currentTarget.dataset.pulling;
    e.currentTarget.style.setProperty("--pull", "0");
  };
  return {
    onPointerDown(e: PointerEvent<HTMLElement>) {
      if (e.pointerType !== "mouse" && e.isPrimary) finger.current = { id: e.pointerId, x: e.clientX, y: e.clientY, swiping: false };
    },
    onPointerMove(e: PointerEvent<HTMLElement>) {
      const from = finger.current;
      if (e.pointerId !== from?.id) return;
      const [dx, dy] = [e.clientX - from.x, e.clientY - from.y];
      if (!from.swiping) {
        const kind = swipeKind(dx, dy);
        if (kind === "scroll") finger.current = null;
        if (kind !== "times") return;
        from.swiping = true;
        e.currentTarget.dataset.pulling = "";
      }
      e.currentTarget.style.setProperty("--pull", String(pulled(dx)));
    },
    onPointerUp: end,
    onPointerCancel: end,
  };
}
