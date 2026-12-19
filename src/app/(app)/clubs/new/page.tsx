import type { Metadata } from "next";
import { PageHeader } from "@/components/ui/page-header";
import { NewClubForm } from "./new-club-form";

export const metadata: Metadata = { title: "New club" };

export default function NewClubPage() {
  return (
    <div className="max-w-lg">
      <PageHeader back={{ href: "/clubs", label: "Clubs" }} title="Start a club" description="You'll be the owner. Invite people once it's set up." />
      <NewClubForm />
    </div>
  );
}
