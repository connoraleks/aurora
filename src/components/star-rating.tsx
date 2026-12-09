import { toStars } from "@/domain/reviews";
import { cn } from "@/lib/cn";

const STAR = "M12 2.5l2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.4l-5.9 3.1 1.2-6.5L2.5 9.4l6.6-.9z";

/** One star, filled 0, 0.5 or 1. */
export function Star({ fill, className }: { fill: 0 | 0.5 | 1; className?: string }) {
  return (
    <svg viewBox="0 0 24 24" className={cn("size-4", className)} aria-hidden>
      <path d={STAR} className="fill-surface-sunken stroke-line-strong" strokeWidth="1" />
      {fill > 0 && (
        <path d={STAR} className="fill-accent" style={fill === 0.5 ? { clipPath: "inset(0 50% 0 0)" } : undefined} />
      )}
    </svg>
  );
}

/** Read-only stars for a 1–10 rating. */
export function Stars({ rating, className, starClassName }: { rating: number; className?: string; starClassName?: string }) {
  const stars = toStars(rating);
  return (
    <span className={cn("inline-flex items-center gap-0.5", className)} role="img" aria-label={`${stars} out of 5 stars`}>
      {[1, 2, 3, 4, 5].map((i) => (
        <Star key={i} fill={stars >= i ? 1 : stars >= i - 0.5 ? 0.5 : 0} className={starClassName} />
      ))}
    </span>
  );
}
