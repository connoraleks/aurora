import type { ComponentProps } from "react";
import { cn } from "@/lib/cn";

export function Card({ className, ...props }: ComponentProps<"div">) {
  return <div className={cn("glass rounded-2xl", className)} {...props} />;
}

/**
 * A card's title line. What sits beside the title (a count, a link, a small button) stands on the
 * title's own baseline, so the two read as one line.
 */
export function CardHeader({ className, ...props }: ComponentProps<"div">) {
  return <div className={cn("flex items-baseline justify-between gap-4 px-card pt-card", className)} {...props} />;
}

export function CardTitle({ className, ...props }: ComponentProps<"h2">) {
  return <h2 className={cn("font-display text-xl font-semibold tracking-tight text-ink", className)} {...props} />;
}

export function CardBody({ className, ...props }: ComponentProps<"div">) {
  return <div className={cn("px-card py-card", className)} {...props} />;
}
