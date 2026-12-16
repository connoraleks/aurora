import Link from "next/link";

export function BrandMark({ className = "size-7" }: { className?: string }) {
  return (
    <svg viewBox="0 0 32 32" className={className} aria-hidden="true">
      <defs>
        <linearGradient id="aurora-mark" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#e8a44a" />
          <stop offset="0.5" stopColor="#d9645a" />
          <stop offset="1" stopColor="#7b5ea7" />
        </linearGradient>
      </defs>
      <rect width="32" height="32" rx="9" fill="url(#aurora-mark)" />
      {/* An open book whose pages rise like an aurora */}
      <path d="M7 21.5c3-1.6 6-1.6 9 0 3-1.6 6-1.6 9 0V11c-3-1.6-6-1.6-9 0-3-1.6-6-1.6-9 0z" fill="none" stroke="#fff" strokeWidth="1.8" strokeLinejoin="round" />
      <path d="M16 11v10.5" stroke="#fff" strokeWidth="1.8" strokeLinecap="round" />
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
