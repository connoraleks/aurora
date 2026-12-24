/** "3 new" on a Discussion button: unread comments and replies in that book's discussion. */
export function NewCount({ n }: { n: number }) {
  return (
    // Read out as part of the button: "Discussion 2 new".
    <span className="ml-1.5 rounded-full bg-accent px-1.5 py-px text-[11px] font-semibold leading-4 text-accent-ink tabular-nums">
      {n > 99 ? "99+" : n} new
    </span>
  );
}
