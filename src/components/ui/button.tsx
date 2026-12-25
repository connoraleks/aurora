import Link from "next/link";
import type { ComponentProps } from "react";
import { cn } from "@/lib/cn";
import { PendingButton } from "./pending-button";

type Variant = "primary" | "secondary" | "ghost" | "danger";
type Size = "sm" | "md" | "lg";
/**
 * Which edge of its row or card a button without a fill sits on. A ghost button is words inside
 * an invisible pill, so left alone its words start a pill's padding in from everything above
 * them. `start` or `end` pulls the pill out by that padding: the words line up with the text,
 * dividers and fields around them, and the hover pill and the touch area hang past the edge.
 * Not for a ghost button beside a filled one in the middle of a row.
 */
type Edge = "start" | "end";

const base =
  "inline-flex items-center justify-center gap-2 rounded-full font-semibold transition-[color,background-color,border-color,opacity,scale] duration-150 select-none active:scale-[0.97] disabled:pointer-events-none disabled:opacity-(--faded) aria-busy:pointer-events-none aria-busy:opacity-80";

const variants: Record<Variant, string> = {
  primary: "bg-primary text-primary-ink hover:bg-primary-hover shadow-sm",
  secondary: "glass text-ink hover:border-line-strong hover:bg-surface-sunken",
  ghost: "text-ink-muted hover:text-ink hover:bg-surface-sunken",
  danger: "bg-danger text-bg hover:opacity-90",
};

const sizes: Record<Size, string> = {
  // Looks 32px tall; on touch screens the tappable area reaches 44px (the pad in globals.css).
  sm: "h-8 px-3.5 text-sm",
  md: "h-10 px-5 text-[15px]",
  lg: "h-12 px-7 text-base",
};

// The same numbers as the sideways padding in `sizes`.
const edges: Record<Edge, Record<Size, string>> = {
  start: { sm: "-ml-3.5", md: "-ml-5", lg: "-ml-7" },
  end: { sm: "-mr-3.5", md: "-mr-5", lg: "-mr-7" },
};

export function buttonClasses({
  variant = "primary",
  size = "md",
  edge,
  className,
}: { variant?: Variant; size?: Size; edge?: Edge; className?: string } = {}) {
  return cn(base, variants[variant], sizes[size], edge && edges[edge][size], className);
}

export function Button({
  variant,
  size,
  edge,
  className,
  type = "button",
  ...props
}: ComponentProps<"button"> & { variant?: Variant; size?: Size; edge?: Edge }) {
  const classes = buttonClasses({ variant, size, edge, className });
  if (type === "submit") return <PendingButton type="submit" className={classes} {...props} />;
  return <button type={type} className={classes} {...props} />;
}

export function ButtonLink({
  variant,
  size,
  edge,
  className,
  ...props
}: ComponentProps<typeof Link> & { variant?: Variant; size?: Size; edge?: Edge }) {
  return <Link className={buttonClasses({ variant, size, edge, className })} {...props} />;
}
