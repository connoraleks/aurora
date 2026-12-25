import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getMyProfile } from "@/lib/data";
import { getMyPage } from "@/lib/profile-space";
import { getViewer } from "@/lib/supabase/server";
import { Walkthrough } from "./walkthrough";

export const metadata: Metadata = { title: "Make it yours" };

/**
 * A short walk through the ways to make Book Worms yours: theme, picture, bookcase, and where the rest is.
 * Opens by itself once (Home sends you here, `start=1`), then from Settings, Search and What's new.
 * Left at any point; every pick is saved as it's made. The iPhone app has the same steps plus the app icon and widgets
 * (ios/Aurora/MakeItYours/MakeItYoursView.swift).
 */
export default async function MakeItYoursPage({ searchParams }: PageProps<"/make-it-yours">) {
  const [page, profile, viewer, params] = await Promise.all([getMyPage(), getMyProfile(), getViewer(), searchParams]);
  if (!page || !profile || !viewer) redirect("/sign-in");
  const cover = page.library.find((b) => b.id === page.themeBookId) ?? page.topBooks[0];
  return (
    <Walkthrough
      byItself={params.start === "1"}
      me={{ id: viewer.id, name: profile.display_name, picture: profile.avatar_url, plate: page.bookplate }}
      theme={page.theme}
      appWide={page.appWide}
      look={page.look}
      shelfLook={page.shelfLook}
      ready={{ cards: page.cardsReady, shelf: page.shelfLookReady, back: page.shelfBackReady }}
      status={page.status.text}
      cover={cover?.cover_url ?? null}
      books={page.library.slice(0, 4)}
    />
  );
}
