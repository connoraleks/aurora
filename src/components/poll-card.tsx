import { managePollAction, votePollAction } from "@/app/(app)/clubs/[clubId]/polls/actions";
import { PersonLink } from "@/components/person-link";
import { MoreMenu, MoreMenuDivider, MoreMenuSubmit } from "@/components/ui/more-menu";
import type { PollRow } from "@/lib/data";
import { cn } from "@/lib/cn";

export function isPollOpen(poll: Pick<PollRow, "closed_at" | "closes_at">, now: number = Date.now()) {
  return !poll.closed_at && (!poll.closes_at || new Date(poll.closes_at).getTime() > now);
}

/** A poll with live counts. Tap an option to vote; tap your choice again to take it back. */
export function PollCard({ poll, clubId, viewerId, canManage }: { poll: PollRow; clubId: string; viewerId: string; canManage: boolean }) {
  const open = isPollOpen(poll);
  const voters = new Set(poll.votes.map((v) => v.user_id)).size;
  const max = Math.max(1, ...poll.options.map((o) => poll.votes.filter((v) => v.option_id === o.id).length));

  return (
    <div className="flex flex-col gap-3">
      <div className="flex items-start justify-between gap-2">
        <div className="flex min-w-0 flex-col gap-0.5">
          <p className="font-medium">{poll.question}</p>
          <p className="text-xs text-ink-faint">
            <PersonLink username={poll.creator?.username} className="tap-target">
              {poll.creator?.display_name ?? "A member"}
            </PersonLink>{" "}
            · {voters} {voters === 1 ? "voter" : "voters"}
            {poll.allow_multiple && " · pick any"}
            {!open && " · closed"}
          </p>
        </div>
        {canManage && (
          // Closing and deleting wait behind the three dots, away from the options people tap to vote.
          <MoreMenu label={`More for the poll "${poll.question}"`} className="-mt-1 -mr-1.5">
            {open && (
              <form action={managePollAction}>
                <input type="hidden" name="clubId" value={clubId} />
                <input type="hidden" name="pollId" value={poll.id} />
                <input type="hidden" name="op" value="close" />
                <MoreMenuSubmit>Close poll</MoreMenuSubmit>
              </form>
            )}
            {open && <MoreMenuDivider />}
            <form action={managePollAction}>
              <input type="hidden" name="clubId" value={clubId} />
              <input type="hidden" name="pollId" value={poll.id} />
              <input type="hidden" name="op" value="delete" />
              <MoreMenuSubmit danger>Delete poll</MoreMenuSubmit>
            </form>
          </MoreMenu>
        )}
      </div>
      <ul className="flex flex-col gap-1.5">
        {poll.options.map((o) => {
          const count = poll.votes.filter((v) => v.option_id === o.id).length;
          const mine = poll.votes.some((v) => v.option_id === o.id && v.user_id === viewerId);
          const content = (
            <>
              <span
                aria-hidden
                className={cn("absolute inset-y-0 left-0 rounded-md", mine ? "bg-accent-soft" : "bg-surface-sunken")}
                style={{ width: `${(count / max) * 100}%` }}
              />
              <span className="relative flex w-full items-center justify-between gap-2">
                <span className={cn(mine && "font-medium text-accent")}>
                  {mine && "✓ "}
                  {o.label}
                </span>
                <span className="text-xs text-ink-muted tabular-nums">{count}</span>
              </span>
            </>
          );
          const box = "relative flex w-full overflow-hidden rounded-md border border-line px-3 py-2 text-left text-sm";
          return (
            <li key={o.id}>
              {open ? (
                <form action={votePollAction}>
                  <input type="hidden" name="clubId" value={clubId} />
                  <input type="hidden" name="optionId" value={o.id} />
                  <input type="hidden" name="op" value={mine ? "unvote" : "vote"} />
                  <button type="submit" aria-pressed={mine} className={cn(box, "hover:border-line-strong")}>
                    {content}
                  </button>
                </form>
              ) : (
                <div className={box}>{content}</div>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
