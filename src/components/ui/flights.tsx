"use client";

import { Component, createContext, createRef, type ReactNode } from "react";

/** A light spring, written out as a CSS easing: a little past the end and back. */
function springEasing(damping = 0.72, points = 40): string {
  const w = 11 / damping;
  const d = w * Math.sqrt(1 - damping * damping);
  const at = (t: number) => 1 - Math.exp(-damping * w * t) * (Math.cos(d * t) + ((damping * w) / d) * Math.sin(d * t));
  const values = Array.from({ length: points + 1 }, (_, i) => (i === points ? 1 : at(i / points).toFixed(4)));
  return `linear(${values.join(",")})`;
}

const ARRIVE = "cubic-bezier(0.22, 0.8, 0.24, 1)"; // --ease-arrive
let spring: string | undefined;

/** How something that is moved by hand, or flies to its place, comes to rest. */
export function springs(): string {
  spring ??= CSS.supports("transition-timing-function", "linear(0, 1)") ? springEasing() : ARRIVE;
  return spring;
}

/** The person asked for less motion: the new state just shows. */
export const standsStill = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

const FLIGHT = "flight";

/** Lets go of any flight an element is in, so its own place can be measured. */
export function land(el: Element) {
  for (const a of el.getAnimations()) if (a.id === FLIGHT) a.cancel();
}

function fly(el: Element, frames: Keyframe[], options: KeyframeAnimationOptions) {
  return el.animate(frames, { fill: "backwards", ...options, id: FLIGHT });
}

/** Above its neighbors until it lands. */
function above(el: HTMLElement, flight: Animation) {
  el.style.zIndex = "9";
  const down = () => el.style.removeProperty("z-index");
  flight.onfinish = down;
  flight.oncancel = down;
}

interface Seen {
  blocks: Map<string, DOMRect>;
  covers: Map<string, DOMRect>;
  /** The block a hand was holding. */
  lifted: string | undefined;
  height: number;
}

/** Runs `change` on the page inside a `Flights`, and lets what it moved settle from where it was. */
export const SettleContext = createContext<(change: () => void) => void>((change) => change());

/**
 * Whatever moves inside it travels: each time it's drawn again, a thing slides from where it was
 * to where it is now, instead of jumping there. Mark what can move:
 *
 *   data-block="row:<id>"  a row or tile, which slides as one piece while it stays one
 *   data-cover="<id>"      a book's cover, which flies from one block, or one page, to another
 *   data-enter             words and buttons that fade in with a new block or a new page
 *   data-draw              a line that draws itself on a new page (give it `pathLength={1}`)
 *
 * A new `page` is a different view of the same things. With Reduce Motion on nothing travels.
 */
export class Flights extends Component<{ page: string; className?: string; children: ReactNode }, object, Seen | null> {
  private box = createRef<HTMLDivElement>();
  private ready = false;
  private frame = 0;

  componentDidMount() {
    // What this device remembers shows a moment after the page does: that isn't a move.
    this.frame = requestAnimationFrame(() => {
      this.frame = requestAnimationFrame(() => {
        this.ready = true;
      });
    });
  }

  componentWillUnmount() {
    cancelAnimationFrame(this.frame);
    this.ready = false;
  }

  getSnapshotBeforeUpdate() {
    return this.look();
  }

  componentDidUpdate(before: { page: string }, _state: object, seen: Seen | null) {
    if (seen) this.play(seen, before.page !== this.props.page);
  }

  private settle = (change: () => void) => {
    const seen = this.look();
    change();
    if (seen) this.play(seen, false);
  };

  private all(mark: string): HTMLElement[] {
    return [...(this.box.current?.querySelectorAll<HTMLElement>(`[data-${mark}]`) ?? [])];
  }

  private look(): Seen | null {
    // Out of sight behind another step, nothing has a place to fly from.
    if (!this.ready || !this.box.current?.offsetHeight || standsStill()) return null;
    const places = (mark: "block" | "cover") => new Map(this.all(mark).map((el) => [el.dataset[mark]!, el.getBoundingClientRect()]));
    return { blocks: places("block"), covers: places("cover"), lifted: this.all("lifted")[0]?.dataset.block, height: this.box.current.offsetHeight };
  }

  private play(seen: Seen, turned: boolean) {
    const box = this.box.current!;
    const fresh = new Set<Element>();
    const blocks = this.all("block").filter((el) => {
      if (seen.blocks.has(el.dataset.block!)) return true;
      fresh.add(el);
      return false;
    });
    // A cover in a block that stays goes along with it.
    const covers = this.all("cover").filter((el) => {
      const block = el.closest("[data-block]");
      return seen.covers.has(el.dataset.cover!) && (!block || fresh.has(block));
    });
    [...blocks, ...covers].forEach(land);

    const moves = blocks.map((el) => ({ el, from: seen.blocks.get(el.dataset.block!)!, to: el.getBoundingClientRect() }));
    const flights = covers.map((el) => ({ el, from: seen.covers.get(el.dataset.cover!)!, to: el.getBoundingClientRect() }));
    for (const { el, from, to } of moves) {
      // Center to center: a lifted row is drawn a little bigger.
      const x = from.left + from.width / 2 - to.left - to.width / 2;
      const y = from.top + from.height / 2 - to.top - to.height / 2;
      if (Math.abs(x) < 1 && Math.abs(y) < 1) continue;
      const move = fly(el, [{ transform: `translate(${x}px, ${y}px)` }, { transform: "none" }], { duration: 420, easing: springs() });
      // The one just let go of stays above the ones that made room for it.
      if (el.dataset.block === seen.lifted) above(el, move);
    }
    flights.forEach(({ el, from, to }, i) => {
      const x = from.left - to.left;
      const y = from.top - to.top;
      if (Math.abs(x) < 1 && Math.abs(y) < 1 && Math.abs(from.width - to.width) < 1) return;
      const flight = fly(
        el,
        [
          { transformOrigin: "0 0", transform: `translate(${x}px, ${y}px) scale(${from.width / to.width})` },
          { transformOrigin: "0 0", transform: "none" },
        ],
        { duration: turned ? 620 : 480, easing: springs(), delay: turned ? Math.min(i, 6) * 35 : 0 },
      );
      above(el.closest<HTMLElement>("[data-block]") ?? el, flight);
    });

    for (const block of fresh) {
      fly(block, [{ backgroundColor: "transparent", borderColor: "transparent" }, {}], { duration: 380, easing: ARRIVE });
    }
    this.all("enter")
      .filter((el) => turned || fresh.has(el.closest("[data-block]")!))
      .forEach((el, i) =>
        fly(el, [{ opacity: 0, transform: turned ? "translateY(8px)" : "translateX(-8px)" }, { opacity: 1, transform: "none" }], {
          duration: 340,
          easing: ARRIVE,
          delay: turned ? 140 + Math.min(i, 8) * 30 : 120,
        }),
      );
    if (turned) {
      for (const line of this.all("draw")) fly(line, [{ strokeDashoffset: 1 }, { strokeDashoffset: 0 }], { duration: 380, easing: ARRIVE, delay: 320 });
    }

    // What's under it on the page slides too.
    land(box);
    const height = box.offsetHeight;
    if (Math.abs(height - seen.height) > 1) {
      box.style.overflowY = "clip";
      const grow = fly(box, [{ height: `${seen.height}px` }, { height: `${height}px` }], { duration: turned ? 480 : 360, easing: ARRIVE });
      const open = () => box.style.removeProperty("overflow-y");
      grow.onfinish = open;
      grow.oncancel = open;
    }
  }

  render() {
    return (
      <SettleContext value={this.settle}>
        <div ref={this.box} className={this.props.className}>
          {this.props.children}
        </div>
      </SettleContext>
    );
  }
}
