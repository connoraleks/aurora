/**
 * Soft blurred colour behind every screen, Lore-style. Colours come from theme tokens
 * (--glow-1..3); pass `tint` to lean the glow toward a book (e.g. the cover's colour).
 */
export function AmbientGlow({ tint }: { tint?: string | null }) {
  return (
    <div
      aria-hidden
      className="pointer-events-none fixed inset-0 -z-10 overflow-hidden"
      style={{ opacity: "calc(var(--glow-opacity) * var(--backdrop-scale, 1))" }}
    >
      {/* Anchored to the content column, not the viewport corners, so wide screens stay lit where you read. */}
      <div className="relative mx-auto h-full max-w-[90rem]">
        <div
          className="absolute -top-48 -left-40 size-[44rem] rounded-full blur-[140px]"
          style={{ background: tint ?? "var(--glow-1)" }}
        />
        <div
          className="absolute top-24 -right-40 size-[38rem] rounded-full blur-[140px]"
          style={{ background: "var(--glow-2)" }}
        />
        <div
          className="absolute -bottom-56 left-1/3 size-[36rem] rounded-full blur-[150px] opacity-70"
          style={{ background: "var(--glow-3)" }}
        />
      </div>
    </div>
  );
}
