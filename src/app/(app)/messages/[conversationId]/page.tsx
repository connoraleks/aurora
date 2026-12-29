import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { getChat } from "@/lib/chat";
import { getMyProfile } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { Chat } from "./chat";

export const metadata: Metadata = { title: "Chat" };

export default async function ChatPage({ params }: PageProps<"/messages/[conversationId]">) {
  const { conversationId } = await params;
  if (!z.uuid().safeParse(conversationId).success) notFound();
  const [chat, me, timeZone] = await Promise.all([getChat(conversationId), getMyProfile(), getViewerTimeZone()]);
  if (!chat || !me) notFound();
  return <Chat key={conversationId} conversation={chat.conversation} page={chat.page} shared={chat.books} viewerId={me.id} filterProfanity={me.filter_profanity} timeZone={timeZone} />;
}
