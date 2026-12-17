import { SharePictureButton } from "@/components/share-picture";
import {
  PORTRAIT_CAPTION,
  PORTRAIT_DATES_HIDDEN,
  PORTRAIT_EMPTY,
  formatShares,
  hasPortrait,
  portraitFacts,
  portraitHeadline,
  type ReaderPortrait,
} from "@/domain/reader-portrait";
import { shareCardFileName } from "@/domain/share-card";

const eyebrow = "text-page-accent text-xs font-semibold uppercase tracking-wider";
// Paper, ebook, audiobook shares of one bar: the page's accent, lighter for each smaller share.
const SHADES = ["opacity-100", "opacity-60", "opacity-30"];

/**
 * The reader portrait on a profile: a headline and a few lines the app writes from the reading
 * log (src/domain/reader-portrait.ts). Others see it when they can see the reader's library;
 * the owner also gets a picture of it to share, and a note before there's enough to draw one.
 */
export function ReaderPortraitPanel({ portrait, isMe, timeZone }: { portrait: ReaderPortrait | null; isMe: boolean; timeZone: string }) {
  const ready = hasPortrait(portrait);
  if (!ready && !(isMe && portrait)) return null;
  const facts = ready ? portraitFacts(portrait) : [];
  const shares = ready ? formatShares(portrait) : [];
  return (
    <section aria-labelledby="portrait-title" className="glass flex flex-col gap-4 rounded-[28px] p-5">
      <div className="flex flex-col gap-1">
        <h2 id="portrait-title" className={eyebrow}>
          Reader portrait
        </h2>
        {ready ? (
          <p className="font-page text-2xl font-semibold leading-tight tracking-tight text-ink sm:text-3xl">{portraitHeadline(portrait)}</p>
        ) : (
          <p className="text-sm text-ink-muted">{PORTRAIT_EMPTY}</p>
        )}
      </div>
      {facts.length > 0 && (
        <dl className="grid grid-cols-1 gap-x-8 gap-y-3 sm:grid-cols-2">
          {facts.map((fact) => (
            <div key={fact.key} className="flex flex-col gap-0.5">
              <dt className="text-xs text-ink-muted">{fact.label}</dt>
              <dd className="text-sm text-ink">
                {fact.value}
                {fact.key === "formats" && shares.length > 1 && (
                  <span aria-hidden className="mt-1.5 flex h-1.5 w-full max-w-64 gap-0.5 overflow-hidden rounded-full">
                    {shares.map((share, i) => (
                      <span key={share.format} className={`bg-page-accent ${SHADES[i]}`} style={{ flexGrow: Math.max(share.percent, 2), flexBasis: 0 }} />
                    ))}
                  </span>
                )}
              </dd>
            </div>
          ))}
        </dl>
      )}
      {ready && (
        <p className="text-xs text-ink-faint">
          {PORTRAIT_CAPTION}
          {isMe && portrait.datesHidden ? ` ${PORTRAIT_DATES_HIDDEN}` : ""}
        </p>
      )}
      {ready && isMe && (
        <SharePictureButton
          label="Share as picture"
          note="The picture shows your portrait as it reads here. It doesn't name you."
          request={{
            endpoint: "/api/v1/share-card",
            payload: { kind: "portrait", tz: timeZone },
            linkPath: "/",
            fileName: shareCardFileName("portrait"),
            alt: "Your reader portrait on a picture to share",
          }}
        />
      )}
    </section>
  );
}
