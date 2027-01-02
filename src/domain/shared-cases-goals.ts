import { finishByLabel, finishPlan, latestFinishBy, planLine, type DailyAverage, type FinishGoal, type PlanCopy } from "./finish-by";
import { homeLead, homeRows, homeStripCount, homeToStore, isUsualHomeOrder, resolveHome, shownHomeCards, type HomeCard } from "./home-arrangement";
import { paceProgress, startingUnit, suggestEnd, suggestTarget, weekLabel, type PaceGoal, type PaceUnit } from "./pace-goal";
import { goalNextText, goalPicks, goalRateText, goalShelf, goalSpots, goalStart, goalVersusText } from "./goal-shelf";
import { describeToday } from "./rings";
import { ask, type SharedCases } from "./shared-cases-ask";
import { countFinished, goalOrder, shelfGoalLine, shelfGoalPace } from "./shelf-goals";
import { goalPromptText, goalTargetText, goalYearFirst, type GoalChoice, type UpcomingGoal } from "./stats";

// Your goals and Home's own order (shared-cases.ts says what these are for).

const TODAY = "2026-12-29";

const book = (known: Partial<PlanCopy>): PlanCopy => ({ percent: 0, format: null, pages: null, seconds: null, ...known });
const pace = (known: Partial<PaceGoal>): PaceGoal => ({ unit: "pages", from: 18, target: 22, endsOn: "2027-01-31", ...known });
const books: GoalChoice = { unit: "books", target: 24 };

export const GOALS_CASES: Record<string, SharedCases> = {
  "goal-target": ask("src/domain/stats.ts", [books, { unit: "books", target: 1 }, { unit: "pages", target: 5000 }, { unit: "hours", target: 1 }] as GoalChoice[], goalTargetText),
  "goal-prompt-text": ask("src/domain/stats.ts", [true, false], goalPromptText),
  "goal-shelf-offer": ask("src/domain/goal-shelf.ts", [null, 0, 3, 12, 18, 24, 30, 70, 2000], (lastYear) => ({ picks: goalPicks(2027, lastYear), start: goalStart(lastYear) })),
  "goal-shelf-rate": ask("src/domain/goal-shelf.ts", [1, 2, 3, 5, 6, 8, 9, 12, 18, 24, 30, 51, 52, 60, 78, 104, 364, 365, 1000], goalRateText),
  "goal-shelf-versus": ask(
    "src/domain/goal-shelf.ts",
    [
      { books: 24, lastYear: 18, soFar: false },
      { books: 18, lastYear: 18, soFar: false },
      { books: 12, lastYear: 18, soFar: true },
      { books: 1000, lastYear: null, soFar: false },
    ],
    ({ books, lastYear, soFar }) => goalVersusText(books, 2027, lastYear, soFar),
  ),
  "goal-shelf-next": ask(
    "src/domain/goal-shelf.ts",
    [
      { books: 24, finished: 0, book: { title: "Dracula", percent: 42.9 }, startsLater: false },
      { books: 24, finished: 3, book: { title: "Dracula", percent: 0.4 }, startsLater: false },
      { books: 24, finished: 3, book: null, startsLater: false },
      { books: 24, finished: 24, book: null, startsLater: false },
      { books: 24, finished: 0, book: null, startsLater: true },
    ],
    goalNextText,
  ),
  "goal-shelf-books": ask("src/domain/goal-shelf.ts", [1, 24, 31, 61, 1000], goalShelf),
  "goal-shelf-spots": ask("src/domain/goal-shelf.ts", [{ books: 4, finished: 1, percent: 42.9 }, { books: 2, finished: 5, percent: null }], ({ books, finished, percent }) => goalSpots(books, finished, percent)),
  "goal-year-first": ask(
    "src/domain/stats.ts",
    [
      { year: 2026, goal: books, upcoming: null },
      { year: 2026, goal: null, upcoming: null },
      { year: 2026, goal: books, upcoming: { year: 2027, goal: null } },
      { year: 2026, goal: null, upcoming: { year: 2027, goal: null } },
      { year: 2026, goal: null, upcoming: { year: 2027, goal: books } },
    ] as { year: number; goal: GoalChoice | null; upcoming: UpcomingGoal | null }[],
    ({ year, goal, upcoming }) => goalYearFirst(year, goal, upcoming),
  ),
  "finish-plan": ask(
    "src/domain/finish-by.ts",
    [
      { copy: book({ percent: 40, pages: 384 }), finishBy: "2027-01-10", average: { pages: 21, minutes: 0 } },
      { copy: book({ percent: 40, pages: 384 }), finishBy: "2027-01-02", average: { pages: 21, minutes: 0 } },
      { copy: book({ percent: 0, pages: 900 }), finishBy: "2027-01-10", average: { pages: 1, minutes: 0 } },
      { copy: book({ percent: 40, pages: 384 }), finishBy: TODAY, average: null },
      { copy: book({ percent: 50, pages: 56 }), finishBy: "2026-12-30", average: { pages: 0, minutes: 40 } },
      { copy: book({ percent: 99.9, pages: 384 }), finishBy: "2027-01-10", average: { pages: 1, minutes: 0 } },
      { copy: book({ percent: 25, format: "audiobook", pages: 384, seconds: 36_000 }), finishBy: "2027-01-10", average: { pages: 3, minutes: 31 } },
      { copy: book({ percent: 25, format: "audiobook", pages: 384 }), finishBy: "2027-01-10", average: { pages: 3, minutes: 31 } },
      { copy: book({ percent: 10 }), finishBy: "2027-01-10", average: { pages: 3, minutes: 31 } },
      { copy: book({ percent: 10, pages: 200 }), finishBy: "2026-12-28", average: null },
      { copy: book({ percent: 100, pages: 200 }), finishBy: "2027-01-10", average: null },
    ] as { copy: PlanCopy; finishBy: string; average: DailyAverage | null }[],
    ({ copy, finishBy, average }) => {
      const plan = finishPlan(copy, finishBy, TODAY, average);
      return { plan: plan && { perDay: plan.perDayText, fits: plan.fits, note: plan.paceNote }, line: planLine(plan, finishBy, TODAY) };
    },
  ),
  "finish-label": ask(
    "src/domain/finish-by.ts",
    [
      { finishBy: "2027-01-10", club: null },
      { finishBy: "2027-10-25", club: null },
      { finishBy: "2027-10-24", club: null },
      { finishBy: "2027-01-14", club: { id: "c1", name: "Early Birds" } },
    ] as Pick<FinishGoal, "finishBy" | "club">[],
    (goal) => finishByLabel(goal, TODAY),
  ),
  "finish-latest": ask("src/domain/finish-by.ts", [TODAY, "2027-03-01"], latestFinishBy),
  "shelf-goal": ask(
    "src/domain/shelf-goals.ts",
    [
      { finished: 2, total: 5, finishBy: "2027-03-20" },
      { finished: 2, total: 5, finishBy: null },
      { finished: 2, total: 5, finishBy: "2026-12-28" },
      { finished: 0, total: 0, finishBy: "2027-03-20" },
      { finished: 1, total: 1, finishBy: null },
      { finished: 5, total: 5, finishBy: "2027-03-20" },
      { finished: 4, total: 5, finishBy: "2027-03-20" },
      { finished: 0, total: 5, finishBy: "2027-01-02" },
      { finished: 0, total: 5, finishBy: "2027-01-11" },
      { finished: 0, total: 20, finishBy: "2027-01-02" },
      { finished: 0, total: 2, finishBy: "2027-01-24" },
      { finished: 0, total: 2, finishBy: "2027-01-25" },
      { finished: 3, total: 12, finishBy: TODAY },
    ],
    ({ finished, total, finishBy }) => {
      const count = countFinished([...Array(finished).fill("finished"), ...Array(total - finished).fill("reading")]);
      return { line: shelfGoalLine(count, finishBy, TODAY), pace: shelfGoalPace(count, finishBy, TODAY) };
    },
  ),
  "shelf-goal-order": ask("src/domain/shelf-goals.ts", [["want_to_read", "reading", "finished", "did_not_finish", "finished", "reading"], []], (statuses) =>
    goalOrder(statuses.map((status, id) => ({ id, status }))).map((b) => b.id),
  ),
  "pace-start": ask(
    "src/domain/pace-goal.ts",
    [
      { usual: "pages", average: { pages: 21, minutes: 0 } },
      { usual: "pages", average: { pages: 0, minutes: 34 } },
      { usual: "minutes", average: { pages: 21, minutes: 0 } },
      { usual: "minutes", average: { pages: 21, minutes: 1 } },
      { usual: "minutes", average: { pages: 0, minutes: 0 } },
      { usual: "pages", average: { pages: 499, minutes: 0 } },
      { usual: "minutes", average: { pages: 0, minutes: 1440 } },
    ] as { usual: PaceUnit; average: DailyAverage }[],
    ({ usual, average }) => {
      const unit = startingUnit(usual, average);
      return { unit, target: suggestTarget(average[unit], unit) };
    },
  ),
  "pace-end": ask("src/domain/pace-goal.ts", [TODAY, "2026-12-10", "2026-12-11", "2027-01-31", "2028-02-08", "2028-02-09"], suggestEnd),
  "pace-progress": ask(
    "src/domain/pace-goal.ts",
    [
      { goal: pace({}), now: 21 },
      { goal: pace({}), now: 18 },
      { goal: pace({}), now: 12 },
      { goal: pace({}), now: 22 },
      { goal: pace({ endsOn: "2026-12-01" }), now: 20 },
      { goal: pace({ endsOn: "2026-12-01" }), now: 30 },
      { goal: pace({ unit: "minutes", from: 1000, target: 1200 }), now: 1100 },
      { goal: pace({ unit: "minutes", from: 0, target: 1 }), now: 1 },
    ],
    ({ goal, now }) => paceProgress(goal, now, TODAY),
  ),
  "pace-week": ask("src/domain/pace-goal.ts", [TODAY, "2026-12-22", "2026-12-01"], (endsOn) => weekLabel(endsOn, TODAY)),
  "ring-to-go": ask(
    "src/domain/rings.ts",
    [
      { value: 12, target: 20, closed: false, unit: "pages" as const },
      { value: 19, target: 20, closed: false },
      { value: 67, target: 30, closed: true },
      { value: 1, target: 30, closed: false, unit: "minutes" as const },
      { value: 29, target: 30, closed: false, unit: "minutes" as const },
    ],
    describeToday,
  ),
  "home-order": ask(
    "src/domain/home-arrangement.ts",
    [
      { order: [], hidden: [] },
      { order: [], hidden: ["next", "league"] },
      { order: ["clubs", "shop", "current", "clubs", "week", "also", "next", "friends", "league"], hidden: ["also", "also", "nope"] },
      { order: ["clubs", "week", "current", "next", "friends"], hidden: [] },
      { order: ["next", "week"], hidden: ["current"] },
      { order: ["current", "league", "friends", "week", "also", "clubs", "next"], hidden: [] },
    ],
    ({ order, hidden }) => {
      const home = resolveHome(order, hidden);
      return { order: home.order, shown: shownHomeCards(home), usual: isUsualHomeOrder(home), stored: homeToStore(home) };
    },
  ),
  "home-rows": ask("src/domain/home-arrangement.ts", [["current", "week", "also", "next"], ["week", "next", "current", "also"], ["next", "also"], ["also", "week", "clubs"], []] as HomeCard[][], homeRows),
  "home-lead": ask(
    "src/domain/home-arrangement.ts",
    [
      ["current", "friends", "week", "also", "next"], ["current", "league", "friends", "week"], ["current", "week", "friends", "also"], ["current", "friends", "next", "week"], ["current", "friends"], ["current"],
      ["friends", "current", "week"], ["week", "friends", "current"], ["friends", "league"], [],
    ] as HomeCard[][],
    (cards) => ({ lead: homeLead(cards), strips: homeStripCount(cards) }),
  ),
};
