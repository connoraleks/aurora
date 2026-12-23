import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { PageHeader } from "@/components/ui/page-header";
import { getMyProfile } from "@/lib/data";
import { getMyPage } from "@/lib/profile-space";
import { PageEditor } from "../page-editor";

export const metadata: Metadata = { title: "Bookcase look" };

/**
 * Bookcase look on its own, for the Library's options and your profile's bookcase: the same
 * choices as its step in Customize your page, without the other ten, and back leads to where
 * you opened it. The iPhone app opens the same single step as a sheet.
 */
export default async function BookcaseLookPage() {
  const [page, me] = await Promise.all([getMyPage(), getMyProfile()]);
  if (!page || !me) redirect("/sign-in");
  if (!page.shelfLookReady) redirect("/profile/customize");
  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <PageHeader back={{ href: "/shelf", label: "Library" }} title="Bookcase look" />
      <PageEditor only="shelf-look" page={page} username={me.username} name={me.display_name} genres={me.favorite_genres ?? []} />
    </div>
  );
}
