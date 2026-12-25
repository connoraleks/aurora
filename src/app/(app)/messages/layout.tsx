import { notFound } from "next/navigation";
import { getViewer } from "@/lib/supabase/server";
import { Inbox } from "./inbox";

/** Holds the live signal, so going between the list and a chat doesn't drop it. */
export default async function MessagesLayout({ children }: LayoutProps<"/messages">) {
  const viewer = await getViewer();
  if (!viewer) notFound();
  return <Inbox viewerId={viewer.id}>{children}</Inbox>;
}
