import {
  BOOKPLATE_SMALL,
  bookplateFrame,
  bookplateLabel,
  bookplateLayout,
  contentTone,
  motifPath,
  toneColor,
  type Bookplate,
  type PlateShape,
} from "@/domain/bookplate";
import { cn } from "@/lib/cn";

/**
 * Someone's bookplate: their frame, ink, drawing and initials, printed the same on every
 * theme. Under 40 px a plate with both shows the drawing alone.
 */
export function BookplateMark({
  plate,
  size = 56,
  owner,
  decorative = false,
  label,
  className,
}: {
  plate: Bookplate;
  size?: number;
  /** Whose it is, for the accessible name ("Sam's bookplate: cat, initials S R"). */
  owner?: string;
  /** The whole accessible name, when this isn't a reader's bookplate (a club's emblem). */
  label?: string;
  /** True when the name beside it already says who this is. */
  decorative?: boolean;
  className?: string;
}) {
  const layout = bookplateLayout(plate, size);
  const color = (shape: PlateShape, tone: "fill" | "stroke") => (shape[tone] ? toneColor(shape[tone], plate.ink) : "none");
  const content = toneColor(contentTone(plate.frame), plate.ink);
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 100 100"
      role={decorative ? undefined : "img"}
      aria-label={decorative ? undefined : (label ?? bookplateLabel(plate, owner))}
      aria-hidden={decorative ? true : undefined}
      className={cn("shrink-0", className)}
    >
      {bookplateFrame(plate.frame, size < BOOKPLATE_SMALL).map((shape, i) =>
        shape.kind === "circle" ? (
          <circle key={i} cx={shape.cx} cy={shape.cy} r={shape.r} fill={color(shape, "fill")} stroke={color(shape, "stroke")} strokeWidth={shape.width} />
        ) : (
          <rect
            key={i}
            x={shape.x}
            y={shape.y}
            width={shape.w}
            height={shape.h}
            rx={shape.rx}
            fill={color(shape, "fill")}
            stroke={color(shape, "stroke")}
            strokeWidth={shape.width}
          />
        ),
      )}
      {layout.motif && plate.motif && (
        <path
          d={motifPath(plate.motif)}
          transform={`translate(${layout.motif.x} ${layout.motif.y}) scale(${layout.motif.size / 24})`}
          fill="none"
          stroke={content}
          strokeWidth={layout.motif.stroke}
          strokeLinecap="round"
          strokeLinejoin="round"
        />
      )}
      {layout.initials && (
        <text
          // Letter spacing also trails the last letter; half of it back keeps the word centered.
          x={50 + layout.initials.spacing / 2}
          y={layout.initials.y}
          textAnchor="middle"
          dominantBaseline="central"
          fontSize={layout.initials.size}
          letterSpacing={layout.initials.spacing}
          fontWeight={600}
          fill={content}
          className="font-display"
        >
          {plate.initials}
        </text>
      )}
    </svg>
  );
}
