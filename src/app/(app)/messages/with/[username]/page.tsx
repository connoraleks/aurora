import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";

/** "Message" on a friend's page and menu: opens your conversation with them, made the first time. */
export default async function MessageWithPage({ params }: PageProps<"/messages/with/[username]">) {
  const { username } = await params;
  const supabase = await createClient();
  const { data: person } = await supabase.from("profiles").select("id, username").eq("username", decodeURIComponent(username)).maybeSingle();
  if (!person) notFound();
  const { data: id } = await supabase.rpc("open_conversation", { p_friend: person.id });
  // Not friends (anymore): their page has the way to ask.
  redirect(id ? `/messages/${id}` : `/people/${person.username}`);
}
