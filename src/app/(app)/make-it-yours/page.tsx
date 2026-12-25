import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getMyPage } from "@/lib/profile-space";
import { Walkthrough } from "./walkthrough";

export const metadata: Metadata = { title: "Make it yours" };

/**
 * A short walk through the ways to make Book Worms yours: theme, bookcase, and where the rest is.
 * Opened from What's new, Getting started and Settings, and left at any point; every pick is saved
 * as it's made. The iPhone app has the same steps plus the app icon and widgets
 * (ios/Aurora/MakeItYours/MakeItYoursView.swift).
 */
export default async function MakeItYoursPage() {
  const page = await getMyPage();
  if (!page) redirect("/sign-in");
  const cover = page.library.find((b) => b.id === page.themeBookId) ?? page.topBooks[0];
  return (
    <Walkthrough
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
