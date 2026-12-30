import Link from "next/link";
import type { AchievementFeedItem } from "@/lib/data";
import { ACHIEVEMENTS, tone, unlockTitle } from "@/domain/achievements";
import { AchievementStamp } from "./achievement-stamp";
import { CheerButtons } from "./cheer-buttons";
import { FeedLine, FeedLink, FeedRow, FeedTime } from "./feed-row";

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
    <FeedRow
      picture={
        // The same link as the title beside it, for a finger: a screen reader needs it once.
        <Link href={trophy} tabIndex={-1} aria-hidden className="grid w-10 shrink-0 place-items-center">
          <AchievementStamp glyph={copy?.glyph ?? "✦"} tone={item.yearly ? "gold" : tone(item.level, item.level_count)} size={32} />
        </Link>
      }
    >
      <FeedLine user={item.user} did="earned">
        <FeedLink href={trophy}>{unlockTitle(item.key, item.level, item.level_count, item.yearly)}</FeedLink>
      </FeedLine>
      <span className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <FeedTime at={item.earned_at} time={time} />
        <CheerButtons achievementId={item.id} cheers={item.cheers} viewerId={viewerId} />
      </span>
    </FeedRow>
  );
}
