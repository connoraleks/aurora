import { toggleCheerAction } from "@/app/(app)/friends/actions";
import { CHEER_EMOJI, CHEER_LABEL, tallyCheers, type CheerRow } from "@/domain/social";
import { cn } from "@/lib/cn";

/**
 * 👏 🔥 🎉 under a friend's progress, a new achievement, a book they finished, rated or
 * reviewed (`copyId`), or a shelf they shared (`shelfId`). Tapping gives the cheer; tapping
 * again takes it back. `readOnly` is your own: the cheers you got, as counts.
 */
export function CheerButtons({
  eventId,
  achievementId,
  copyId,
  shelfId,
  cheers,
  viewerId,
  readOnly = false,
}: {
  eventId?: number;
  achievementId?: number;
  copyId?: string;
  shelfId?: string;
  cheers: CheerRow[];
  viewerId: string | null;
  readOnly?: boolean;
}) {
  const pill = "inline-flex h-7 items-center gap-1 rounded-full border px-2 text-sm";
  if (readOnly) {
    const given = tallyCheers(cheers, viewerId).filter((c) => c.count > 0);
    if (given.length === 0) return null;
    return (
      <div className="flex gap-1.5">
        {given.map(({ cheer, count }) => (
          <span key={cheer} role="img" aria-label={`${CHEER_LABEL[cheer]}, ${count}`} className={cn(pill, "border-line text-ink-muted")}>
            <span aria-hidden>{CHEER_EMOJI[cheer]}</span>
            <span aria-hidden className="text-xs tabular-nums">
              {count}
            </span>
          </span>
        ))}
      </div>
    );
  }
  return (
    <div className="flex gap-1.5">
      {tallyCheers(cheers, viewerId).map(({ cheer, count, mine }) => (
        <form key={cheer} action={toggleCheerAction}>
          {eventId !== undefined && <input type="hidden" name="eventId" value={eventId} />}
          {achievementId !== undefined && <input type="hidden" name="achievementId" value={achievementId} />}
          {copyId !== undefined && <input type="hidden" name="copyId" value={copyId} />}
          {shelfId !== undefined && <input type="hidden" name="shelfId" value={shelfId} />}
          <input type="hidden" name="cheer" value={cheer} />
          <input type="hidden" name="on" value={mine ? "false" : "true"} />
          <button
            type="submit"
            aria-pressed={mine}
            aria-label={`${CHEER_LABEL[cheer]}${count > 0 ? `, ${count}` : ""}`}
            className={cn(pill, "transition-colors", mine ? "border-accent bg-accent-soft text-ink" : "border-line text-ink-muted hover:border-line-strong")}
          >
            <span aria-hidden>{CHEER_EMOJI[cheer]}</span>
            {count > 0 && <span className="text-xs tabular-nums">{count}</span>}
          </button>
        </form>
      ))}
    </div>
  );
}
