import { SOFT_GLOW } from "@/components/soft-glow";

/**
 * Soft coloured light behind every screen, Lore-style. Colours come from theme tokens
 * (--glow-1..3); pass `tint` to lean the glow toward a book (e.g. the cover's colour).
 * Drawn with gradients rather than blur filters: same look, and phones don't have to
 * re-blur three screen-sized discs whenever something above them changes.
 */
export function AmbientGlow({ tint }: { tint?: string | null }) {
  return (
    <div
      aria-hidden
      className="ambient-glow pointer-events-none fixed inset-0 -z-10 transform-gpu overflow-hidden [contain:strict]"
      style={{ opacity: "calc(var(--glow-opacity) * var(--backdrop-scale, 1))" }}
    >
      {/* Anchored to the content column, not the viewport corners, so wide screens stay lit where you read. */}
      <div className="relative mx-auto h-full max-w-[90rem]">
        <div className="absolute -top-48 -left-40 size-[44rem] scale-[1.8]" style={{ background: SOFT_GLOW(tint ?? "var(--glow-1)") }} />
        <div className="absolute top-24 -right-40 size-[38rem] scale-[1.8]" style={{ background: SOFT_GLOW("var(--glow-2)") }} />
        <div className="absolute -bottom-56 left-1/3 size-[36rem] scale-[1.8] opacity-70" style={{ background: SOFT_GLOW("var(--glow-3)") }} />
      </div>
    </div>
  );
}
