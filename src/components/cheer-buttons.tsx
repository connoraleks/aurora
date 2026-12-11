import { toggleCheerAction } from "@/app/(app)/friends/actions";
import { CHEER_EMOJI, CHEER_LABEL, tallyCheers, type CheerRow } from "@/domain/social";
import { cn } from "@/lib/cn";

/** 👏 🔥 🎉 under a friend's progress. Tapping gives the cheer; tapping again takes it back. */
export function CheerButtons({ eventId, cheers, viewerId }: { eventId: number; cheers: CheerRow[]; viewerId: string | null }) {
  return (
    <div className="flex gap-1.5">
      {tallyCheers(cheers, viewerId).map(({ cheer, count, mine }) => (
        <form key={cheer} action={toggleCheerAction}>
          <input type="hidden" name="eventId" value={eventId} />
          <input type="hidden" name="cheer" value={cheer} />
          <input type="hidden" name="on" value={mine ? "false" : "true"} />
          <button
            type="submit"
            aria-pressed={mine}
            aria-label={`${CHEER_LABEL[cheer]}${count > 0 ? `, ${count}` : ""}`}
            className={cn(
              "inline-flex h-7 items-center gap-1 rounded-full border px-2 text-sm transition-colors",
              mine ? "border-accent bg-accent-soft text-ink" : "border-line text-ink-muted hover:border-line-strong",
            )}
          >
            <span aria-hidden>{CHEER_EMOJI[cheer]}</span>
            {count > 0 && <span className="text-xs tabular-nums">{count}</span>}
          </button>
        </form>
      ))}
    </div>
  );
}
