import { cn } from "@/lib/cn";

/** `xs` stands in a label's line on a shelf: one letter. */
const sizes = { xs: "size-3.5 text-[0.5rem]", sm: "size-7 text-xs", md: "size-9 text-sm", lg: "size-14 text-lg" } as const;

function initials(name: string) {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  return ((parts[0]?.[0] ?? "?") + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase();
}

// Stable warm hue per name, so avatars without photos are still distinguishable.
function hue(name: string) {
  let h = 0;
  for (const ch of name) h = (h * 31 + ch.charCodeAt(0)) % 360;
  return h;
}

export function Avatar({
  name,
  src,
  size = "md",
  outlined = false,
  className,
}: {
  name: string;
  src?: string | null;
  size?: keyof typeof sizes;
  /** A ring in the accent color: for the place you change your picture, where the edge has to be easy to see. */
  outlined?: boolean;
  className?: string;
}) {
  const classes = cn("inline-flex shrink-0 items-center justify-center overflow-hidden rounded-full font-semibold", sizes[size], outlined && "ring-2 ring-accent", className);
  if (src) {
    // eslint-disable-next-line @next/next/no-img-element -- photos come from the project's storage
    return <img src={src} alt={name} referrerPolicy="no-referrer" className={cn(classes, "object-cover")} />;
  }
  return (
    <span
      role="img"
      aria-label={name}
      className={classes}
      style={{ backgroundColor: `oklch(0.86 0.06 ${hue(name)})`, color: `oklch(0.32 0.07 ${hue(name)})` }}
    >
      {size === "xs" ? initials(name).slice(0, 1) : initials(name)}
    </span>
  );
}
