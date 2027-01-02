import { goalShelf, goalSpots } from "@/domain/goal-shelf";
import { SHELF_BACK_WOOD, SHELF_MATERIALS } from "@/domain/shelf-look";

const board = SHELF_MATERIALS.walnut;
const back = SHELF_BACK_WOOD.walnut;

/**
 * A yearly goal as a walnut shelf, one book for each (goalShelf in src/domain/goal-shelf.ts; rules in
 * globals.css). With `filled` the goal is set: every book is an empty spot, until what's been
 * finished and the book being read fill it. GoalShelfView in the iPhone app draws the same.
 */
export function GoalShelf({ books, filled, label }: { books: number; filled?: { finished: number; percent: number | null }; label: string }) {
  const { perRow, rows } = goalShelf(books);
  const spots = filled && goalSpots(books, filled.finished, filled.percent);
  return (
    <div
      role="img"
      aria-label={label}
      className="goal-shelf"
      style={
        {
          "--shelf-top": board.top,
          "--shelf-from": board.faceFrom,
          "--shelf-to": board.faceTo,
          "--shelf-edge": board.edge,
          "--back-from": back.from,
          "--back-to": back.to,
          "--per-row": perRow,
        } as React.CSSProperties
      }
    >
      {rows.map((row, r) => (
        <div key={r} className="goal-shelf-row">
          {row.map((spine, i) => {
            const full = spots?.[r * perRow + i];
            return (
              // Keyed by its place: only a book that's new to the shelf drops in.
              <span
                key={i}
                className={full === undefined ? "goal-spine" : full === 1 ? "goal-spine" : "goal-spot"}
                style={
                  {
                    height: `${spine.height * 100}%`,
                    "--spine": spine.color,
                    "--full": `${(full ?? 1) * 100}%`,
                    animationDelay: `${(i % 12) * 18}ms`,
                  } as React.CSSProperties
                }
              />
            );
          })}
        </div>
      ))}
    </div>
  );
}
