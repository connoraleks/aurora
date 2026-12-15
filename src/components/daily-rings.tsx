import type { Ring, RingKey } from "@/domain/rings";

const COLORS: Record<RingKey, string> = {
  today: "var(--accent)",
  week: "var(--success)",
  streak: "var(--ring-streak)",
};

/** Three concentric rings, outermost first, like activity rings for reading. */
export function RingStack({ rings, size = 112, stroke }: { rings: readonly Ring[]; size?: number; stroke?: number }) {
  const width = stroke ?? Math.max(6, Math.round(size / 9));
  const gap = Math.max(2, Math.round(width / 4));
  const label = rings.map((r) => `${r.label}: ${r.caption}`).join(". ");
  return (
    <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} role="img" aria-label={label} className="shrink-0 -rotate-90">
      {rings.map((ring, i) => {
        const r = size / 2 - width / 2 - i * (width + gap);
        if (r <= width / 2) return null;
        const circumference = 2 * Math.PI * r;
        const color = COLORS[ring.key];
        return (
          <g key={ring.key}>
            <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={color} strokeOpacity={0.18} strokeWidth={width} />
            {ring.fraction > 0 && (
              <circle
                cx={size / 2}
                cy={size / 2}
                r={r}
                fill="none"
                stroke={color}
                strokeWidth={width}
                strokeLinecap="round"
                strokeDasharray={`${Math.max(0.001, ring.fraction) * circumference} ${circumference}`}
              />
            )}
          </g>
        );
      })}
    </svg>
  );
}

/** The rings with a legend: what each one counts and how close it is. */
export function DailyRings({ rings, size = 112 }: { rings: readonly Ring[]; size?: number }) {
  return (
    <div className="flex items-center gap-5">
      <RingStack rings={rings} size={size} />
      <ul className="flex min-w-0 flex-col gap-2">
        {rings.map((ring) => (
          <li key={ring.key} className="flex items-baseline gap-2 text-sm">
            <span aria-hidden className="size-2.5 shrink-0 translate-y-[-1px] rounded-full" style={{ background: COLORS[ring.key] }} />
            <span className="font-semibold text-ink">{ring.label}</span>
            <span className="text-ink-muted">
              {ring.caption}
              {ring.closed && " ✓"}
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}
