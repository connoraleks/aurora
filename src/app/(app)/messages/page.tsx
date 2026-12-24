import type { Metadata } from "next";
import { SocialTabs } from "@/components/social-tabs";
import { ButtonLink } from "@/components/ui/button";
import { getConversations } from "@/lib/chat";
import { getMyProfile } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { ConversationList } from "./conversation-list";

export const metadata: Metadata = { title: "Messages" };

/** Social's third part: your clubs' chats and your friends' messages in one list, newest first. */
export default async function MessagesPage() {
  const [conversations, me, timeZone] = await Promise.all([getConversations(), getMyProfile(), getViewerTimeZone()]);
  if (!me) return null;
  return (
    <>
      <SocialTabs active="messages" />
      <div className="mx-auto flex w-full max-w-3xl flex-col gap-4">
        <div className="flex items-center justify-between gap-3">
          <h1 className="font-display text-3xl font-semibold tracking-tight text-ink">Messages</h1>
          <ButtonLink href="/messages/new" size="sm">
            New message
          </ButtonLink>
        </div>
        <ConversationList initial={conversations} viewerId={me.id} filterProfanity={me.filter_profanity} timeZone={timeZone} />
      </div>
    </>
  );
}
