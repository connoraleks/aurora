import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { TrophyRoom } from "@/components/trophy-case";
import { PageHeader } from "@/components/ui/page-header";
import { describe } from "@/domain/achievements";
import { possessive } from "@/domain/words";
import { getAchievements } from "@/lib/data";
import { getMyBookcaseLook } from "@/lib/profile-space";
import { getViewerTimeZone } from "@/lib/time-zone";
import { personPlace } from "../person-place";

export const metadata: Metadata = { title: "Trophies" };

/**
 * All of a reader's trophies, behind the number on their profile and behind a trophy in the
 * friends feed (`?trophy=<key>` opens on that one). It shows to everybody who can see their
 * library, also when they took the Achievements card off their page.
 */
export default async function TrophiesPage({
  params,
  searchParams,
}: {
  params: Promise<{ username: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const [{ username }, query] = await Promise.all([params, searchParams]);
  const place = await personPlace(username);
  if (!place) return null;
  const { whose } = place;
  const [board, timeZone, look] = await Promise.all([getAchievements(place.readerId), getViewerTimeZone(), whose.mine ? getMyBookcaseLook() : null]);
  if (!board) throw new Error("Couldn't load these trophies.");
  // Not somebody whose library you can see: there is no such page.
  if (board.length === 0) notFound();
  const views = board.map(describe);
  return (
    <>
      <PageHeader back={place.back} title={`${whose.mine ? "Your" : possessive(whose.name)} trophies`} description={`${views.filter((v) => v.earned).length} earned`} />
      <TrophyRoom
        views={views}
        opensOn={typeof query.trophy === "string" ? query.trophy : null}
        isMe={whose.mine}
        firstName={whose.mine ? "" : whose.name}
        timeZone={timeZone}
        keepsakesOut={look?.keepsakes}
      />
    </>
  );
}
