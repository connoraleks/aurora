import Link from "next/link";
import type { AchievementFeedItem } from "@/lib/data";
import { ACHIEVEMENTS, tone, unlockTitle } from "@/domain/achievements";
import { AchievementStamp } from "./achievement-stamp";
import { CheerButtons } from "./cheer-buttons";

/** "Ana earned Doorstopper" in the friends feed, with cheers. */
export function AchievementFeedRow({
  item,
  viewerId,
  time,
}: {
  item: AchievementFeedItem;
  viewerId: string | null;
  time: string;
}) {
  const copy = ACHIEVEMENTS[item.key];
  // The trophy opens on their trophies page: what it took, and the others they have.
  const trophy = `/people/${item.user.username}/trophies?trophy=${encodeURIComponent(item.key)}`;
  return (
    <li className="flex items-start gap-3 py-3 text-sm">
      {/* The same link as the title beside it, for a finger: a screen reader needs it once. */}
      <Link href={trophy} tabIndex={-1} aria-hidden className="shrink-0">
        <AchievementStamp glyph={copy?.glyph ?? "✦"} tone={item.yearly ? "gold" : tone(item.level, item.level_count)} size={32} />
      </Link>
      <span className="flex min-w-0 flex-1 flex-col gap-2">
        <span>
          <Link href={`/people/${item.user.username}`} className="font-medium hover:text-accent">
            {item.user.display_name}
          </Link>{" "}
          earned{" "}
          <Link href={trophy} className="font-medium hover:text-accent">
            {unlockTitle(item.key, item.level, item.level_count, item.yearly)}
          </Link>
        </span>
        <CheerButtons achievementId={item.id} cheers={item.cheers} viewerId={viewerId} />
      </span>
      <time dateTime={item.earned_at} className="shrink-0 text-xs text-ink-faint">
        {time}
      </time>
    </li>
  );
}
