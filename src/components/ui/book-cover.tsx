import { cn } from "@/lib/cn";

/**
 * Cover image, or a typographic placeholder when there isn't one.
 * Always has meaningful alt text (the old app used alt="" everywhere).
 */
export function BookCover({
  title,
  authors,
  src,
  className,
}: {
  title: string;
  authors?: string[];
  src?: string | null;
  className?: string;
}) {
  const alt = `Cover of ${title}${authors?.length ? ` by ${authors.join(", ")}` : ""}`;
  const frame = cn("aspect-[2/3] w-24 shrink-0 overflow-hidden rounded-sm shadow-md", className);
  if (src) {
    // eslint-disable-next-line @next/next/no-img-element -- covers come from Google Books / Open Library
    return <img src={src} alt={alt} className={cn(frame, "object-cover")} />;
  }
  return (
    <div role="img" aria-label={alt} className={cn(frame, "bg-aurora flex flex-col justify-between p-2 text-white")}>
      <span className="font-display text-[13px] leading-tight font-semibold [text-wrap:balance]">{title}</span>
      {authors?.[0] && <span className="text-[10px] opacity-80">{authors[0]}</span>}
    </div>
  );
}
