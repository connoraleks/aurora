import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { PageHeader } from "@/components/ui/page-header";
import { getMyProfile } from "@/lib/data";
import { getMyPage } from "@/lib/profile-space";
import { PageEditor } from "./page-editor";

export const metadata: Metadata = { title: "Customize your page" };

export default async function CustomizePage() {
  const [page, me] = await Promise.all([getMyPage(), getMyProfile()]);
  if (!page || !me) redirect("/sign-in");
  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <PageHeader
        title="Customize your page"
        description="Make your profile yours: a status line, a theme, a theme book and your Top 8. Friends sign your guestbook at the bottom."
      />
      <PageEditor page={page} username={me.username} />
    </div>
  );
}
