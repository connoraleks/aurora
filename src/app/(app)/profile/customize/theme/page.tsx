import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { PageHeader } from "@/components/ui/page-header";
import { getMyProfile } from "@/lib/data";
import { getMyPage } from "@/lib/profile-space";
import { PageEditor } from "../page-editor";

export const metadata: Metadata = { title: "Theme" };

/**
 * Theme and colors, for Settings and Search: the Theme step of Customize your page with Bookcase
 * look over it, and nothing else. Back and Save lead to where you opened it. The iPhone app opens
 * the same as a sheet.
 */
export default async function ThemePage() {
  const [page, me] = await Promise.all([getMyPage(), getMyProfile()]);
  if (!page || !me) redirect("/sign-in");
  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <PageHeader back={{ href: "/settings#appearance", label: "Settings" }} title="Theme" />
      <PageEditor only="theme" page={page} username={me.username} name={me.display_name} genres={me.favorite_genres ?? []} />
    </div>
  );
}
