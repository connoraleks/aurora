import { cn } from "@/lib/cn";
import { Cross } from "./menu-icons";

/**
 * The ✕ that puts a card away, in the card's top corner. Its strokes end exactly on the card's
 * content edge and sit level with the first line of the title beside it; the round hover area
 * and the 44px touch area hang past both. Same as CardCloseButton in the iPhone app.
 *
 * Works in a CardHeader or any row whose right side is the card's content edge.
 */
export function CardCloseButton({ label, onClick, className }: { label: string; onClick: () => void; className?: string }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      title={label}
      // 32px round, the 16px drawing centered, its strokes 4px inside the drawing: 12px to pull back.
      className={cn(
        "-my-0.5 -mr-3 grid size-8 shrink-0 place-items-center self-start rounded-full text-ink-faint hover:bg-surface-sunken hover:text-ink focus-visible:outline-2 focus-visible:outline-accent",
        className,
      )}
    >
      <Cross strokeWidth={1.8} />
    </button>
  );
}
