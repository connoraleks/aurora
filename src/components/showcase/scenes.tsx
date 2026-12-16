import { Phone } from "./phone";

/*
 * Concept-art screens for the signed-out showcase. Books and people are made up, so the page
 * never shows anyone's real reading or someone else's cover art.
 */

export const BOOKS: Record<string, { title: string; authors: string[] }> = {
  lantern: { title: "The Lantern Keeper", authors: ["Mara Ellison"] },
  orchard: { title: "The Glass Orchard", authors: ["Theo Vance"] },
  rivers: { title: "A Map of Quiet Rivers", authors: ["Ines Calder"] },
  pines: { title: "Hollow Pines", authors: ["R. J. Okafor"] },
  salt: { title: "Salt and Starlight", authors: ["June Hartley"] },
  ember: { title: "Ember Season", authors: ["Cal Whitmore"] },
};

/** Lock screen with Book Worms notifications. */
export function NotificationsScene({ className }: { className?: string }) {
  const items = [
    { title: "Thursday Night Readers", body: "Meeting tomorrow at 7 PM. Up to chapter 14.", when: "now" },
    { title: "Priya cheered you on", body: "“You’re flying through The Lantern Keeper!”", when: "12m" },
    { title: "New pick is in", body: "Salt and Starlight won the vote. Happy reading!", when: "1h" },
  ];
  return (
    <Phone
      className={className}
      time=""
      label="A lock screen with three Book Worms notifications: a meeting reminder, a cheer from a friend, and the result of the club vote."
      screenClassName="bg-[radial-gradient(circle_at_30%_20%,var(--glow-2),transparent_60%),radial-gradient(circle_at_80%_90%,var(--glow-1),transparent_55%)]"
    >
      <div className="flex flex-1 flex-col items-center px-3 pt-6">
        <p className="text-xs font-semibold text-ink-muted">Saturday, December 13</p>
        <p className="font-display text-6xl leading-none font-semibold text-ink">9:41</p>
        <div className="mt-auto mb-10 flex w-full flex-col gap-2">
          {items.map((n) => (
            <div key={n.title} className="flex gap-2.5 rounded-2xl bg-surface-raised/90 p-2.5 shadow-md">
              <span className="mt-0.5 size-7 shrink-0 rounded-[0.5rem] bg-aurora" />
              <div className="min-w-0 flex-1 text-[10px] leading-snug">
                <p className="flex justify-between">
                  <b className="text-ink">{n.title}</b>
                  <span className="text-ink-faint">{n.when}</span>
                </p>
                <p className="text-ink-muted">{n.body}</p>
              </div>
            </div>
          ))}
        </div>
      </div>
    </Phone>
  );
}
