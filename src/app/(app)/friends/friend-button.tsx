import { Button } from "@/components/ui/button";
import { respondFriendAction, sendFriendRequestAction } from "./actions";

/** Where you stand with someone Search found. `asked` is the request they sent you, by its id. */
export type FriendStanding = { is: "friend" } | { is: "asked"; friendshipId: string } | { is: "sent" } | { is: "none" };

/** What to say about it in the place of a username. */
export const standingNote = (standing: FriendStanding): string | undefined => (standing.is === "friend" ? "Friend" : standing.is === "asked" ? "Friend request" : undefined);

/** The button beside someone in Search: Add, Accept when they asked you already, nothing for a friend. */
export function FriendButton({ userId, standing }: { userId: string; standing: FriendStanding }) {
  if (standing.is === "friend") return null;
  if (standing.is === "sent") return <span className="self-center text-xs text-ink-faint">Requested</span>;
  if (standing.is === "asked")
    return (
      <form action={respondFriendAction}>
        <input type="hidden" name="friendshipId" value={standing.friendshipId} />
        <input type="hidden" name="op" value="accept" />
        <Button type="submit" size="sm">
          Accept
        </Button>
      </form>
    );
  return (
    <form action={sendFriendRequestAction}>
      <input type="hidden" name="userId" value={userId} />
      <Button type="submit" size="sm" variant="secondary">
        Add
      </Button>
    </form>
  );
}
