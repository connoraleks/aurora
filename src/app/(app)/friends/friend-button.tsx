import { Button } from "@/components/ui/button";
import { respondFriendAction, sendFriendRequestAction } from "./actions";

/** Where you stand with someone Search found. `asked` is the request they sent you, by its id. */
export type FriendStanding = { is: "friend" } | { is: "asked"; friendshipId: string } | { is: "sent" } | { is: "none" };

type Overview = { friends: { id: string }[]; incoming: { id: string; friendshipId: string }[]; outgoing: { id: string }[] };

/** Where you stand with anybody, from your friends and the requests that went either way. */
export function standingWith(overview: Overview | null): (userId: string) => FriendStanding {
  const friends = new Set(overview?.friends.map((f) => f.id));
  const sent = new Set(overview?.outgoing.map((p) => p.id));
  const asked = new Map(overview?.incoming.map((p) => [p.id, p.friendshipId]));
  return (id) => {
    const friendshipId = asked.get(id);
    return friends.has(id) ? { is: "friend" } : friendshipId ? { is: "asked", friendshipId } : { is: sent.has(id) ? "sent" : "none" };
  };
}

/** What to say about it in the place of a username. */
export const standingNote = (standing: FriendStanding): string | undefined => (standing.is === "friend" ? "Friend" : standing.is === "asked" ? "Friend request" : undefined);

/** Takes a request, or takes one back. */
export function FriendshipButton({ id, op, label, variant = "ghost" }: { id: string; op: "accept" | "remove"; label: string; variant?: "ghost" | "primary" }) {
  return (
    <form action={respondFriendAction}>
      <input type="hidden" name="friendshipId" value={id} />
      <input type="hidden" name="op" value={op} />
      <Button type="submit" size="sm" variant={variant} edge={variant === "ghost" ? "end" : undefined}>
        {label}
      </Button>
    </form>
  );
}

/** Asks someone to be friends. */
export function AddFriendButton({ userId, label = "Add" }: { userId: string; label?: string }) {
  return (
    <form action={sendFriendRequestAction}>
      <input type="hidden" name="userId" value={userId} />
      <Button type="submit" size="sm" variant="secondary">
        {label}
      </Button>
    </form>
  );
}

/** The button beside someone in Search: Add, Accept when they asked you already, nothing for a friend. */
export function FriendButton({ userId, standing }: { userId: string; standing: FriendStanding }) {
  if (standing.is === "friend") return null;
  if (standing.is === "sent") return <span className="self-center text-xs text-ink-faint">Requested</span>;
  if (standing.is === "asked") return <FriendshipButton id={standing.friendshipId} op="accept" label="Accept" variant="primary" />;
  return <AddFriendButton userId={userId} />;
}
