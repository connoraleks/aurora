import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { PageHeader } from "@/components/ui/page-header";
import { resolveHome } from "@/domain/home-arrangement";
import { createClient, getViewer } from "@/lib/supabase/server";
import { ArrangeHomeForm } from "./arrange-form";

export const metadata: Metadata = { title: "Arrange Home" };

export default async function ArrangeHomePage() {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) redirect("/sign-in");
  const { data } = await supabase
    .from("user_settings")
    .select("home_order, home_hidden")
    .eq("user_id", viewer.id)
    .maybeSingle<{ home_order: string[]; home_hidden: string[] }>();
  return (
    <div className="mx-auto flex max-w-xl flex-col gap-6">
      <PageHeader
        back={{ href: "/home", label: "Home" }}
        title="Arrange Home"
        description="Put Home's cards in your order and switch off the ones you don't use. It's the same on the website and the iPhone app."
      />
      <ArrangeHomeForm saved={resolveHome(data?.home_order, data?.home_hidden)} />
    </div>
  );
}
