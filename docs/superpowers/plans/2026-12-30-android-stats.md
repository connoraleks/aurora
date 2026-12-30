# Android Stats and Reading History Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Home shows your week, and it opens your stats and a calendar of what you read on any day, where an entry can be deleted and a missed day fixed, as on the iPhone.

**Architecture:** The website already works all of it out (`/api/v1/stats`, `/api/v1/history`), so Android reads the same answers. The stats come with the Library, as they do now, with more of the answer read. History has a model of its own that keeps the months it has seen. A streak fix is two database functions.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, Roborazzi.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 4: `home-week`, `stats`, `history`, `streak-fix`), `ios/Aurora/Stats/{StatsView,StatsViews,StreakFixPanel,DailyRings,HistoryView}.swift`, `ios/Aurora/Home/HomeView.swift` (`ThisWeekCard`), `ios/Aurora/Domain/{ReadingHistory,StreakFix}.swift`, `ios/Aurora/Services/ReadingStats.swift`, `src/domain/{stats,history,streak-fix,rings}.ts`.

Part 4 is five pull requests: this one; books in numbers with reading speed and finish times; goals and Arrange Home; sharing pictures; quotes.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- Words are the iPhone's in US English. Back arrow on pages. 48 dp targets, 4.5:1 text, text grows with the phone.
- Nothing looks saved until the database said yes, or it's visibly put back. A lost answer is looked up before it's called a failure. Double taps do nothing.
- No dead buttons: the links to Goals, the share pictures, books in numbers, reading speeds and Saved words come with their own parts. Time read in the app comes with the reader. "Almost there" comes with the stamps page.
- A saved copy from an older version of the app still opens: every new field of `ReadingStats` has a default.
- Covers only through `BookCover`; percents through `Percent`.

## Review Focus

- The first day ever, a year with nothing finished, a day with only percent or only a timed sitting, 1,000 pages and more in a day.
- Offline with a saved copy, offline without one, the website failing while the Library loads: never "No stats yet" for somebody who has some.
- Turning months quickly, an answer that comes for a month you've left, deleting an entry while a month loads, a lost answer to a delete or a fix.
- Midnight and a time zone that isn't the database's: "today" is the website's answer, and no later day can be picked.
- Largest text and TalkBack: the bars, the year of squares, the calendar's days and the chips each say what they are once.

---

### Task 1: The rules

**Files:** Create `src/domain/shared-cases-stats.ts` (joined in `shared-cases.ts`), `android/rules/.../{ReadingDays,StreakFix,HistoryCalendar,GoalPace}.kt`, tests of the same names.

**Produces:**
- `data class DayActivity(date, pages, seconds, listenedPages: Int?, percent: Double, minutes: Int?)` (serializable), `object ReadingDays { effort(day): Double; wasRead(day): Boolean; short(day): String; amount(pages, seconds): String; hours(seconds): String; streak(current, atRisk, week: List<DayActivity>): String; daysRead(count): String; months(counts, through): String }`. Cases `stats-day` (`dayEffort`, `readOnDay`, `shortAmount`), `stats-amount` (`describeAmount`, `formatHours`). `streak`, `daysRead`, `months` are ported with the iPhone's tests, because the website keeps them in a component.
- `object StreakFix { shows(week, hasActivity); note(left); error(message: String?); short(date); long(date); says(day) }` with `FixDay(date, state: FixState)`, `FixWeek(days, left)`. Cases `fix-note`, `fix-error`, `fix-day`, `fix-shows`.
- `object HistoryCalendar { month(day); add(month, n); lastDay(month); weeks(month): List<List<String?>>; dayToShow(month, today, lastWithReading, asked); monthTitle(month); dayTitle(day, today) }`. Cases `history-grid` (`monthGrid`), `history-months` (`addMonths`, `lastDayOf`), `history-day` (`dayToShow`).
- `data class GoalPace(target, finished, percent, delta, status, perMonthNeeded, daysLeft: Int?, unit: String?) { count; words }`. Cases `goal-count`, `goal-pace` (`goalCount`, `describeGoalPace`).

- [ ] Write the case file, run `npm run -s cases`, read the answers.
- [ ] Write the four tests against the cases and see them fail to compile; write the rules; `/tmp/g.sh :rules:test --tests '*ReadingDays*' …`. Expected: PASS.
- [ ] Commit.

### Task 2: What's asked and saved

**Files:** Create `data/StatsRows.kt`, `data/StatsBackend.kt`, `data/SupabaseStats.kt`; modify `data/BookRows.kt` (moves `ReadingStats`), `Backend.kt`, `SupabaseBackend.kt`, `library/ShelfModel.kt`, `FakeBackend.kt`. Tests `SupabaseStatsTest.kt`, `ShelfModelTest.kt`.

**Produces:**
- `ReadingStats` with `streaks`, `thisWeek`, `lastSevenDays`, `year`, `heatmap`, `allTime`, `hasActivity`, `goal`, `yearGoal`, `rings`, `streakFix` beside `today` and `estimates`, each with a default; `currentGoal`; `known: Boolean` (false for a copy from before this part)
- `ReadingHistory(month, today, firstMonth, readingDays, summary, days)`, `Day(date, level, fixed, summary, books)`, `Book(userBookId, bookId, title, coverUrl, summary, entries: List<Entry>)`, `Entry` = a `LogEvent` with `previousPage`; `day(date)`, `without(entryId)`
- `interface StatsBackend { history(month: String?, zone): ReadingHistory; fixDay(day, zone); unfixDay(day) }`; `fix_streak_day`'s refusal arrives as `BackendError.code` or `message` for `StreakFix.error`
- `ShelfModel.statsFailed: StateFlow<Boolean>`: the last ask for the stats failed and none are known

- [ ] Tests first: the whole answer decodes; an old saved copy decodes with `known == false`; `history` asks with `tz` and `month`; a refusal says which; `statsFailed` goes on and off again. RED, implement, GREEN, commit.

### Task 3: Home's week

**Files:** Create `stats/StatsParts.kt` (`WeekBars`, `GoalRing`, `GoalSummary`, `StatTile`, `MonthBars`, `YearOfSquares`, `ShadeLegend`), `home/WeekCard.kt`; modify `home/HomeScreen.kt`, `shell/Places.kt` (`StatsKey`, `HistoryKey(day: String?)`), `shell/MainScreen.kt`. Tests `StatsPartsTest.kt`, `HomeScreenTest.kt`.

- `WeekBars(days, today, compact: Boolean, open: ((day: String) -> Unit)?)`: seven bars, a bar of 6 dp at least on a day with reading, each day said once ("Thursday: 40 pages").
- `WeekCard(stats, compact, open)`: title, amount, "See all stats", streak line, bars, and the year's goal under a line when there is one. The whole card is one button.
- On Home: after Continue reading, as in the iPhone's usual order; in two columns it stands beside the book, and Also reading goes below. Nothing when the stats aren't known yet.

- [ ] Tests first (order on Home in one and two columns, the tap, the words TalkBack gets, no card without stats). RED, implement, GREEN, commit.

### Task 4: The Stats page

**Files:** Create `stats/StatsPage.kt`, `stats/DailyRings.kt`, `stats/StreakFixCard.kt`, `stats/StreakFixModel.kt`. Tests `StatsPageTest.kt`, `StreakFixTest.kt`.

- Order: streak line; Daily rings with what each stands at; the tiles Streak, This week, In 2026; "Missed a day?"; Last 7 days (each opens its day); The year; Every day with "History"; All time. Two columns from 600 dp (1,150 at large text): the first five left.
- "Missed a day?": a chip a day, "Read", "Fixed · Undo" or "Mark read". One change at a time; the stats load again after it; a refusal is said in the card. When the answer was lost, the stats are asked again first, and only a day that didn't change is a failure.
- Without stats: "Couldn't load your stats" with "Try again" when the ask failed, a waiting card while it runs.

- [ ] Tests first. RED, implement, GREEN, commit.

### Task 5: Reading history

**Files:** Create `stats/HistoryModel.kt`, `stats/HistoryPage.kt`; share `Entry` from `book/ReadingLog.kt`. Tests `HistoryModelTest.kt`, `HistoryPageTest.kt`.

- `HistoryModel(backend, shelf, startDay)`: `month`, `picked`, `today`, `history: ReadingHistory?`, `failed`; `show(month)`, `pick(day)`, `toToday()`, `retry()`, `delete(entry)`. Months seen are kept until something is logged; the month before is asked for ahead. An answer is kept under its own month, whichever is on screen.
- `HistoryPage`: the month as a calendar (Monday first, shades 0 to 4, a dashed edge on a fixed day, an outline on a day to come, a ring round the picked one), arrows that dim at the first month and this one, "Today", the reading days and what they add up to; under it the day with each book, its cover and name to its page, and its entries, three until "Show all".
- Delete asks first ("Delete this entry?"), is gone at once, and comes back with a message when it wasn't deleted.
- Two columns from 600 dp: calendar left, day right.

- [ ] Tests first, the five of Review Focus's third and fourth lines among them. RED, implement, GREEN, commit.

### Task 6: The phone, pictures and lists

- [ ] `BookPathTest`: log a book, open the week from Home, see today's bar, open today in History, see the entry, delete it.
- [ ] `StatsPictures` (Home with the week, Stats, History; Night, Paper, largest text, tablet), looked at beside the iPhone's.
- [ ] `app-features.ts`: `home-week`, `stats`, `history`, `streak-fix` `android: true` with their screens; `android/README.md`.
- [ ] Full Android check, `tsc`, eslint, vitest `src/domain`, unused code. Commit.
