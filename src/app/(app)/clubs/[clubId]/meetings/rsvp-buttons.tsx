import { Button } from "@/components/ui/button";
import type { RsvpResponse } from "@/lib/data";
import { rsvpAction } from "./actions";

const OPTIONS: { value: RsvpResponse; label: string }[] = [
  { value: "going", label: "Going" },
  { value: "maybe", label: "Maybe" },
  { value: "not_going", label: "Can't make it" },
];

export const RSVP_LABELS = Object.fromEntries(OPTIONS.map((o) => [o.value, o.label])) as Record<RsvpResponse, string>;

/** Three RSVP buttons; the current answer is highlighted and pressing it again clears it. */
export function RsvpButtons({ clubId, meetingId, mine }: { clubId: string; meetingId: string; mine: RsvpResponse | null }) {
  return (
    <div role="group" aria-label="RSVP" className="flex flex-wrap gap-2">
      {OPTIONS.map((o) => (
        <form key={o.value} action={rsvpAction}>
          <input type="hidden" name="clubId" value={clubId} />
          <input type="hidden" name="meetingId" value={meetingId} />
          <input type="hidden" name="response" value={mine === o.value ? "clear" : o.value} />
          <Button type="submit" size="sm" variant={mine === o.value ? "primary" : "secondary"} aria-pressed={mine === o.value}>
            {o.label}
          </Button>
        </form>
      ))}
    </div>
  );
}

export function rsvpCounts(rsvps: { response: RsvpResponse }[]) {
  const going = rsvps.filter((r) => r.response === "going").length;
  const maybe = rsvps.filter((r) => r.response === "maybe").length;
  return [going && `${going} going`, maybe && `${maybe} maybe`].filter(Boolean).join(" · ") || "No RSVPs yet";
}
