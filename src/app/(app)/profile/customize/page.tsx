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
        back={{ href: `/people/${me.username}`, label: "Your profile" }}
        title="Customize your page"
        description="Make your profile yours: a status line, a bookplate, a theme, your Top 8 and favorites, a featured review and shelf, all in the order you choose."
      />
      <PageEditor page={page} username={me.username} name={me.display_name} genres={me.favorite_genres ?? []} />
    </div>
  );
}
