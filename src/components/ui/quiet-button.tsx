import type { ComponentProps } from "react";
import { cn } from "@/lib/cn";

/** Small faint words that do something beside a card's text: "Change", "Cancel". */
export function QuietButton({ className, ...props }: ComponentProps<"button">) {
  return <button type="button" className={cn("tap-target self-start text-sm text-ink-faint hover:text-ink", className)} {...props} />;
}
