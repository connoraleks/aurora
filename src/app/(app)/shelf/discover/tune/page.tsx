import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { PageHeader } from "@/components/ui/page-header";
import { loadTaste } from "@/lib/discovery";
import { createClient, getViewer } from "@/lib/supabase/server";
import { TasteForm } from "./taste-form";

export const metadata: Metadata = { title: "Tune your picks" };

export default async function TunePage() {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) redirect("/sign-in");
  const taste = await loadTaste(supabase, viewer.id);
  return (
    <>
      <PageHeader
        back={{ href: "/shelf/discover", label: "Discover" }}
        title="Tune your picks"
        description="Thirty seconds, all optional. Your answers only shape your own suggestions and nobody else sees them."
      />
      <TasteForm initial={taste} />
    </>
  );
}
