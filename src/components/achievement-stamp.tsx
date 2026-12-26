import { useId } from "react";
import type { Tone } from "@/domain/achievements";
import { cn } from "@/lib/cn";

/**
 * An achievement as a struck metal seal: a scalloped rim, an inner ring and a symbol, with the
 * light crossing it from the top left.
 * Locked ones are drawn as a faint outline.
 */
export function AchievementStamp({
  glyph,
  tone,
  size = 64,
  label,
  className,
}: {
  glyph: string;
  tone: Tone;
  size?: number;
  /** Accessible name; leave out when a visible name sits beside it. */
  label?: string;
  className?: string;
}) {
  const id = useId().replace(/:/g, "");
  const locked = tone === "locked";
  const fill = tone === "aurora" ? `url(#${id}-aurora)` : `url(#${id}-metal)`;
  // Scalloped rim: 18 bumps around the edge.
  const bumps = 18;
  const rim = Array.from({ length: bumps }, (_, i) => {
    const a = (i / bumps) * Math.PI * 2;
    return { x: 50 + Math.cos(a) * 43, y: 50 + Math.sin(a) * 43 };
  });
  const seal = (
    <>
      {rim.map((p, i) => (
        <circle key={i} cx={p.x} cy={p.y} r="7" />
      ))}
      <circle cx="50" cy="50" r="43" />
    </>
  );
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 100 100"
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      className={cn(`stamp-${tone} shrink-0`, !locked && "stamp-struck", className)}
    >
      <defs>
        <linearGradient id={`${id}-aurora`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stopColor="var(--stamp-aurora-1)" />
          <stop offset="50%" stopColor="var(--stamp-aurora-2)" />
          <stop offset="100%" stopColor="var(--stamp-aurora-3)" />
        </linearGradient>
        {/* A bright band crosses the metal, as light does on a coin. */}
        <linearGradient id={`${id}-metal`} x1="0.05" y1="0" x2="0.95" y2="1">
          <stop offset="0%" stopColor="var(--stamp-light)" />
          <stop offset="40%" stopColor="var(--stamp)" />
          <stop offset="51%" stopColor="var(--stamp-light)" />
          <stop offset="62%" stopColor="var(--stamp)" />
          <stop offset="100%" stopColor="var(--stamp-dark)" />
        </linearGradient>
        <radialGradient id={`${id}-shine`} cx="0.35" cy="0.3" r="0.8">
          <stop offset="0%" stopColor="white" stopOpacity="0.45" />
          <stop offset="60%" stopColor="white" stopOpacity="0" />
        </radialGradient>
        {/* Keeps the shine on the seal, so none shows between the scallops. */}
        <clipPath id={`${id}-seal`}>{seal}</clipPath>
      </defs>
      {locked ? (
        <>
          <circle cx="50" cy="50" r="44" fill="none" stroke="var(--stamp)" strokeWidth="2" strokeDasharray="4 5" />
          <text x="50" y="50" textAnchor="middle" dominantBaseline="central" fontSize="34" fill="var(--ink-faint)" className="font-display">
            {`${glyph}\uFE0E`}
          </text>
        </>
      ) : (
        <>
          <g fill={fill}>{seal}</g>
          <circle cx="50" cy="50" r="34" fill="none" stroke="var(--stamp-ink)" strokeOpacity="0.35" strokeWidth="1.5" />
          {/* The lit lower lip of the ring and of the symbol: both are pressed in. */}
          <circle cx="50" cy="51.2" r="34" fill="none" stroke="white" strokeOpacity="0.45" strokeWidth="0.9" />
          <circle cx="50" cy="50" r="30" fill="none" stroke="var(--stamp-ink)" strokeOpacity="0.2" strokeWidth="0.8" strokeDasharray="2 2.5" />
          <text x="50" y="52.2" textAnchor="middle" dominantBaseline="central" fontSize="34" fill="white" fillOpacity="0.5" className="font-display">
            {`${glyph}\uFE0E`}
          </text>
          <text
            x="50"
            y="51"
            textAnchor="middle"
            dominantBaseline="central"
            fontSize="34"
            fill="var(--stamp-ink)"
            fillOpacity="0.78"
            className="font-display"
          >
            {`${glyph}\uFE0E`}
          </text>
          <circle cx="50" cy="50" r="50" fill={`url(#${id}-shine)`} clipPath={`url(#${id}-seal)`} />
        </>
      )}
    </svg>
  );
}
