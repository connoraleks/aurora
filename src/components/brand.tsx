import Link from "next/link";

/**
 * The logo. With your theme across the app its tile takes your accent (`--mark-*` in globals.css);
 * everywhere else, and in the app's own look, it keeps the brand's colors.
 */
export function BrandMark({ className = "size-7" }: { className?: string }) {
  return (
    <svg viewBox="0 0 32 32" className={className} aria-hidden="true">
      <defs>
        <linearGradient id="aurora-mark" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" style={{ stopColor: "var(--mark-start, #e8a44a)" }} />
          <stop offset="0.5" style={{ stopColor: "var(--mark-mid, #d9645a)" }} />
          <stop offset="1" style={{ stopColor: "var(--mark-end, #7b5ea7)" }} />
        </linearGradient>
      </defs>
      <rect width="32" height="32" rx="9" fill="url(#aurora-mark)" />
      {/* An open book whose pages rise like an aurora */}
      <g fill="none" strokeWidth="1.8" style={{ stroke: "var(--mark-ink, #fff)" }}>
        <path d="M7 21.5c3-1.6 6-1.6 9 0 3-1.6 6-1.6 9 0V11c-3-1.6-6-1.6-9 0-3-1.6-6-1.6-9 0z" strokeLinejoin="round" />
        <path d="M16 11v10.5" strokeLinecap="round" />
      </g>
    </svg>
  );
}

export function Wordmark({ href = "/" }: { href?: string }) {
  return (
    <Link href={href} data-brand className="inline-flex items-center gap-2 rounded-md font-display text-lg font-semibold tracking-tight whitespace-nowrap text-ink">
      <BrandMark />
      Book Worms
    </Link>
  );
}
