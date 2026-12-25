import "server-only";

import type { Conversation, MessagePage, OpenConversation } from "@/domain/chat";
import { createClient } from "@/lib/supabase/server";

/** Your conversations, newest first: the first page of the Messages list. */
export async function getConversations(): Promise<Conversation[]> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_conversations");
  if (error) throw error;
  return (data ?? []) as Conversation[];
}

/** One conversation and its newest messages, or null when it isn't yours to read. */
export async function getChat(id: string): Promise<{ conversation: OpenConversation; page: MessagePage } | null> {
  const supabase = await createClient();
  const [conversation, page] = await Promise.all([
    supabase.rpc("conversation", { p_conversation: id }),
    supabase.rpc("chat_messages", { p_conversation: id }),
  ]);
  if (conversation.error) throw conversation.error;
  if (!conversation.data) return null;
  if (page.error) throw page.error;
  return { conversation: conversation.data as OpenConversation, page: page.data as MessagePage };
}

/** A club's chat for the row on its page. Null when it's off, or it can't be read just now: the page never fails over it. */
export async function getClubChat(clubId: string): Promise<Conversation | null> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("club_chat", { p_club: clubId });
  return (data ?? null) as Conversation | null;
}

/** Whether a club has its chat switched on (Club settings). */
export async function getClubChatOn(clubId: string): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase.from("clubs").select("chat_on").eq("id", clubId).maybeSingle<{ chat_on: boolean }>();
  return data?.chat_on ?? true;
}
