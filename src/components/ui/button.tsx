import Link from "next/link";
import type { ComponentProps } from "react";
import { cn } from "@/lib/cn";
import { PendingButton } from "./pending-button";

type Variant = "primary" | "secondary" | "ghost" | "danger";
type Size = "sm" | "md" | "lg";

const base =
  "inline-flex items-center justify-center gap-2 rounded-full font-semibold transition-colors select-none disabled:pointer-events-none disabled:opacity-50 aria-busy:pointer-events-none aria-busy:opacity-80";

const variants: Record<Variant, string> = {
  primary: "bg-primary text-primary-ink hover:bg-primary-hover shadow-sm",
  secondary: "glass text-ink hover:border-line-strong hover:bg-surface-sunken",
  ghost: "text-ink-muted hover:text-ink hover:bg-surface-sunken",
  danger: "bg-danger text-bg hover:opacity-90",
};

const sizes: Record<Size, string> = {
  // Looks 32px tall, but on phones the tappable area reaches 44px (the ::after pad).
  sm: "relative h-8 px-3.5 text-sm after:absolute after:inset-x-0 after:-inset-y-1.5 after:content-[''] sm:after:hidden",
  md: "h-10 px-5 text-[15px]",
  lg: "h-12 px-7 text-base",
};

export function buttonClasses({ variant = "primary", size = "md", className }: { variant?: Variant; size?: Size; className?: string } = {}) {
  return cn(base, variants[variant], sizes[size], className);
}

export function Button({
  variant,
  size,
  className,
  type = "button",
  ...props
}: ComponentProps<"button"> & { variant?: Variant; size?: Size }) {
  const classes = buttonClasses({ variant, size, className });
  if (type === "submit") return <PendingButton type="submit" className={classes} {...props} />;
  return <button type={type} className={classes} {...props} />;
}

export function ButtonLink({
  variant,
  size,
  className,
  ...props
}: ComponentProps<typeof Link> & { variant?: Variant; size?: Size }) {
  return <Link className={buttonClasses({ variant, size, className })} {...props} />;
}
