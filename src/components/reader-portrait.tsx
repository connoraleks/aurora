import { SharePictureButton } from "@/components/share-picture";
import {
  PORTRAIT_CAPTION,
  PORTRAIT_DATES_HIDDEN,
  PORTRAIT_EMPTY,
  formatShares,
  hasPortrait,
  portraitHeadline,
  portraitLines,
  portraitNumbers,
  type FormatShare,
  type ReaderPortrait,
} from "@/domain/reader-portrait";
import { shareCardFileName } from "@/domain/share-card-files";
import { cn } from "@/lib/cn";

const eyebrow = "text-page-accent text-xs font-semibold uppercase tracking-wider";
// Biggest share first: the page's accent, the same at half strength, then a quiet gray.
const SHARE_COLORS = ["var(--page-accent)", "color-mix(in srgb, var(--page-accent) 50%, transparent)", "var(--ink-faint)"];

/**
 * The reader portrait on a profile: a headline, how they read as a ring, a few big numbers and
 * the lines those don't say, all written by the app from the reading log
 * (src/domain/reader-portrait.ts). Others see it when they can see the reader's library; the
 * owner also gets a picture of it to share, and a note before there's enough to draw one.
 */
export function ReaderPortraitPanel({ portrait, isMe, timeZone }: { portrait: ReaderPortrait | null; isMe: boolean; timeZone: string }) {
  const ready = hasPortrait(portrait);
  if (!ready && !(isMe && portrait)) return null;
  const lines = ready ? portraitLines(portrait) : [];
  const numbers = ready ? portraitNumbers(portrait) : [];
  const shares = ready ? formatShares(portrait) : [];
  return (
    // Two columns only for the share button beside the headline; the rest takes the whole width.
    <section
      aria-labelledby="portrait-title"
      className="glass grid grid-cols-[minmax(0,1fr)_auto] gap-x-3 gap-y-4 rounded-[28px] p-card [&>.wide]:col-span-2"
    >
      <div className={cn("flex flex-col gap-1", !(ready && isMe) && "wide")}>
        <h2 id="portrait-title" className={eyebrow}>
          Reader portrait
        </h2>
        {ready ? (
          <p className="font-page text-2xl font-semibold leading-tight tracking-tight text-ink sm:text-3xl">{portraitHeadline(portrait)}</p>
        ) : (
          <p className="text-sm text-ink-muted">{PORTRAIT_EMPTY}</p>
        )}
      </div>
      {ready && isMe && (
        <SharePictureButton
          icon
          label="Share as picture"
          note="The picture shows your portrait as it reads here. It doesn't name you."
          request={{
            endpoint: "/api/v1/share-card",
            payload: { kind: "portrait", tz: timeZone },
            linkPath: "/",
            fileName: shareCardFileName("portrait"),
            alt: "Your reader portrait on a picture to share",
          }}
          className="wide order-last"
        />
      )}
      {(shares.length > 0 || numbers.length > 0) && (
        <div className="wide flex flex-col gap-5 sm:flex-row sm:items-center sm:gap-10">
          {shares.length > 0 && <FormatRing shares={shares} />}
          {numbers.length > 0 && (
            <dl className={cn("grid gap-x-4 gap-y-3 sm:flex sm:gap-8", numbers.length === 4 ? "grid-cols-2" : "grid-cols-3")}>
              {numbers.map((n) => (
                <div key={n.label} className="flex flex-col">
                  <dd className="font-page text-2xl leading-tight font-semibold tracking-tight text-ink tabular-nums">{n.value}</dd>
                  <dt className="text-xs text-ink-muted">{n.label}</dt>
                </div>
              ))}
            </dl>
          )}
        </div>
      )}
      {lines.length > 0 && (
        <dl className="wide grid grid-cols-1 gap-x-8 gap-y-3 sm:grid-cols-2">
          {lines.map((line) => (
            <div key={line.key} className="flex flex-col gap-0.5">
              <dt className="text-xs text-ink-muted">{line.label}</dt>
              <dd className="text-sm text-ink">{line.value}</dd>
            </div>
          ))}
        </dl>
      )}
      {ready && (
        <p className="wide text-xs text-ink-faint">
          {PORTRAIT_CAPTION}
          {isMe && portrait.datesHidden ? ` ${PORTRAIT_DATES_HIDDEN}` : ""}
        </p>
      )}
    </section>
  );
}

/** How they read: a ring with a part for each format, and what each part is beside it. */
function FormatRing({ shares }: { shares: FormatShare[] }) {
  const radius = 40;
  const around = 2 * Math.PI * radius;
  const total = shares.reduce((sum, s) => sum + Math.max(s.percent, 2), 0);
  // A gap between parts; one format alone is a whole ring.
  const gap = shares.length > 1 ? 4 : 0;
  const lengths = shares.map((s) => (Math.max(s.percent, 2) / total) * around);
  return (
    <div className="flex items-center gap-5">
      <svg aria-hidden viewBox="0 0 100 100" className="size-[84px] shrink-0 -rotate-90" fill="none" strokeWidth="14">
        {shares.map((share, i) => (
          <circle
            key={share.format}
            cx="50"
            cy="50"
            r={radius}
            stroke={SHARE_COLORS[i]}
            strokeDasharray={`${Math.max(lengths[i] - gap, 1)} ${around}`}
            strokeDashoffset={-lengths.slice(0, i).reduce((sum, n) => sum + n, 0)}
          />
        ))}
      </svg>
      <ul className="flex flex-col gap-1.5 text-sm text-ink">
        {shares.map((share, i) => (
          <li key={share.format} className="flex items-center gap-2">
            <span aria-hidden className="size-2.5 shrink-0 rounded-full" style={{ background: SHARE_COLORS[i] }} />
            <span>
              {share.label} <span className="tabular-nums">{share.percent}%</span>
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}
