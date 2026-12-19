import Link from "next/link";
import { cn } from "@/lib/cn";

/**
 * The way back from a page that sits under another: "← The Night Owls" above a club's
 * meetings, "← Library" above Add a book. One look and one place (above the title) on every
 * such page, so nobody has to reach for the browser's Back.
 */
export function BackLink({ href, label, className }: { href: string; label: string; className?: string }) {
  return (
    <Link
      href={href}
      aria-label={`Back to ${label}`}
      className={cn("tap-target inline-flex max-w-full items-center gap-1.5 self-start text-sm font-medium text-ink-muted hover:text-ink", className)}
    >
      <span aria-hidden>←</span>
      <span className="truncate">{label}</span>
    </Link>
  );
}
