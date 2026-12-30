# Android Goals and Arrange Home Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Goals page where you set the year, every day, books to finish by a day, shelves to read and reading a little more, a day to finish a book by on its own page, and Home's cards in your own order, as on the iPhone.

**Architecture:** The website's stats answer carries every goal and how it's going, so the page draws that and asks for it again after a change. One account-wide `Goals` model makes every change, straight at the database as the iPhone does. The wording and sums the iPhone does itself (a finish plan, a shelf's pace, a pace goal, Home's arrangement) are rules here, held to the website's by case files. Home's arrangement is a model of its own, kept on the phone so Home opens as you left it.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, Roborazzi.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 4: `arrange-home`, `goal-year`, `goal-daily`, `goal-books`, `goal-more`), `ios/Aurora/Goals/*.swift`, `ios/Aurora/Stats/DailyRings.swift`, `ios/Aurora/Home/{ArrangeHomeSheet,HomeView}.swift`, `ios/Aurora/Domain/{YearGoal,FinishPlan,ShelfGoal,PaceGoal,HomeArrangement}.swift`, `ios/Aurora/Services/{GoalsAPI,HomeArrangementAPI}.swift`, `src/domain/{stats,rings,finish-by,shelf-goals,pace-goal,home-arrangement}.ts`.

This is the third of part 4's five pull requests.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- Words are the iPhone's in US English. ✕ closes a sheet, a back arrow goes back. 48 dp targets, 4.5:1 text, text grows with the phone.
- Limits: a year's goal 1 to 1,000 books, 500,000 pages or 5,000 hours (first 12, 5,000, 100; a step of 1, 250, 5); a day's 1 to 500 pages or 1 to 1,440 minutes (step 5), 1 to 7 reading days a week; a day to finish by from today to 366 days on; a pace goal from one more than you read now to 500 pages or 1,440 minutes.
- Nothing looks saved until the database said yes. A sheet stays open with the reason when it didn't. After a lost answer everything is asked again before anything is said, and a second try never makes a second shelf.
- No dead buttons: "With your clubs" and Home's cards for the league, friends and clubs come with the people stage. An arrangement keeps their places, which the iPhone and the website show.
- Goals are yours alone: private books can have them too.

## Review Focus

- An arrangement made on the iPhone with the clubs first or the league hidden: changing Home here must not lose those places.
- A new shelf's answer that gets lost, then Save again; a shelf or a book that's gone on another device while the sheet is open.
- No goal, a goal reached, a day that has passed, no reading logged at all, December (two years), a stats answer kept by an older version of the app.
- A number typed as nothing, 0, or more than the most; Save with it.
- Continue reading switched off: its book must be under Also reading, and an empty library still says how to start.

---

### Task 1: The rules

**Files:** Create `src/domain/shared-cases-goals.ts` (joined in `shared-cases.ts`), `android/rules/.../{YearGoals,FinishPlan,ShelfGoals,PaceGoals,HomeOrder}.kt` with a test each; modify `StatsRows.kt`'s `Ring` through a rule `Rings.toGo`.

**Produces:**
- `enum GoalUnit(key, label, max, suggest, step, hint) { Books, Pages, Hours; fun name(count) }`; `@Serializable GoalChoice(unit: String, target: Int) { kind: GoalUnit?; text }`; `@Serializable UpcomingGoal(year, goal: GoalChoice?)`; `@Serializable GoalYear(year, goal: GoalChoice?, later: Boolean)`; `@Serializable GoalDraft(unit: GoalUnit, target: Int, saved: GoalChoice?, left: Map<GoalUnit, Int>) { counting(unit): GoalDraft; changed: Boolean; perMonth: String; choice }`; `YearGoals.first(years): GoalYear`, `YearGoals.toSave(drafts: Map<Int, GoalDraft>, shown: Int): List<Int>`.
- `@Serializable DailyAverage(pages, minutes)`, `@Serializable FinishGoal(userBookId, bookId, finishBy, remind, club: Club?)`; `FinishPlan(perDay: String, fits: Boolean?, note: String?)`; `FinishPlans.of(copy: PlanCopy, finishBy, today, average): FinishPlan?`, `.line(plan, finishBy, today)`, `.label(goal, today)`, `.date(day, today)`, `.latest(today)`.
- `@Serializable ShelfGoal(shelfId, finishBy: String?)`; `ShelfGoals.count(statuses): ShelfCount(finished, total)`, `.line(count, finishBy, today)`, `.pace(count, finishBy, today): String?`, `.order(books, status)`.
- `enum PaceUnit(key, max) { Pages, Minutes }`; `@Serializable PaceGoal(unit, from, target, endsOn)`, `@Serializable WeekAverage(endsOn, pages, minutes)`; `PaceGoals.progress(goal, now, today): PaceProgress(headline, detail, reached, over)`, `.startingUnit(usual, average)`, `.suggestTarget(average, unit)`, `.suggestEnd(today)`, `.weekLabel(endsOn, today)`.
- `enum HomeCard(key, label, hint, wide, strip)`; `data class HomeOrder(order: List<HomeCard>, hidden: Set<HomeCard>) { shown; usual: Boolean; stored; placing(cards: List<HomeCard>): HomeOrder; showing(card, on) }`; `HomeOrder.of(order: List<String>, hidden: List<String>)`, `HomeOrder.rows(cards)`. `placing` puts some cards in a new order into the places they had among all of them.
- Cases `goal-target`, `goal-year-first`, `finish-plan`, `finish-label`, `shelf-goal`, `shelf-goal-order`, `pace-start`, `pace-end`, `pace-progress`, `pace-week`, `ring-to-go`, `home-order`, `home-stored`, `home-rows`.

- [ ] Case file, `npm run -s cases`, read the answers.
- [ ] Tests RED, rules, `/tmp/g.sh :rules:test` PASS, commit.

### Task 2: What's asked and saved

**Files:** Create `data/GoalsBackend.kt`, `data/SupabaseGoals.kt`; modify `data/StatsRows.kt`, `data/Backend.kt`, `data/SupabaseBackend.kt`, `FakeBackend.kt`. Test `SupabaseGoalsTest.kt`, `SupabaseStatsTest.kt`.

**Produces:**
- `ReadingStats` with `upcomingGoal: UpcomingGoal?`, `finishGoals: List<FinishGoal>`, `shelfGoals: List<ShelfGoal>`, `weekAverages: List<WeekAverage>`, `paceGoal: PaceGoal?`, `dailyAverage`, `dailyGoal: Int = 20`, `dailyGoalUnit: String = "pages"`, `dailyGoalMinutes: Int = 30`, `weekDaysGoal: Int = 5`; `Ring` with `value`, `target`, `unit`. All with defaults, so a copy kept by an older version still opens.
- `interface GoalsBackend { setYearGoal(year, GoalChoice?); saveDailyGoal(DailyGoal); setFinishBy(shelfId, day, remind); removeFinishBy(shelfId); saveShelfGoal(shelf: String?, name: String?, books: List<String>?, finishBy: String?); removeShelfGoal(shelf); savePaceGoal(PaceGoal); removePaceGoal(); homeOrder(): HomeOrder; saveHomeOrder(HomeOrder) }`, `DailyGoal(pages: Int?, unit: String?, minutes: Int?, weekDays: Int?)` with only what changed, saved in one go.

- [ ] Tests first: each request's address and body (a removed goal sends `p_target: null`; no shelf leaves `p_shelf` null; an arrangement in the usual order is stored empty), and an answer read. RED, implement, GREEN, commit.

### Task 3: Making a change

**Files:** Create `goals/GoalsModel.kt`. Test `GoalsModelTest.kt`.

**Produces:** `Goals(backend, shelf, mine: MyShelves, notes): ViewModel` for the account, each answering an `Outcome`: `setYears(changes: List<Pair<Int, GoalChoice?>>)`, `setDaily(DailyGoal)`, `finishBy(row, day, remind)`, `anyDay(row)`, `makeShelf(name, books, finishBy)`, `useShelf(shelf, finishBy)`, `changeShelf(shelf, added, removed, finishBy)`, `dropShelf(shelf)`, `readMore(PaceGoal)`, `dropPace()`.

- A save asks for the stats again before it answers. When the answer was lost and the stats have it, it's saved.
- `makeShelf`: the name's rules are `OwnShelves.name`'s. When its answer was lost the shelves are asked for: if it's there it's saved, and a later try with that name uses it.
- `changeShelf` goes from the shelf as it is now, not as it was when the sheet opened; without a changed book the books aren't sent.
- A shelf or a book that's gone: what's there is asked for again, and the words say so.

- [ ] Tests first. RED, implement, GREEN, commit.

### Task 4: The year and every day

**Files:** Create `design/NumberStepper.kt`, `goals/{GoalsPage,YearGoal,DailyGoal}.kt`; modify `shell/Places.kt` (`GoalsKey`), `shell/MainScreen.kt`, `stats/RingsCard.kt`, `home/WeekCard.kt`, `home/HomeScreen.kt`, `rules/SearchMatch.kt` and `search/SearchRows.kt` (`SearchPlace.Goals`), an icon `target.xml`. Tests `NumberStepperTest.kt`, `GoalsPageTest.kt`, `HomeScreenTest.kt`, `StatsPageTest.kt`, `MainScreenTest.kt`.

- `NumberStepper(name, value: Int?, range, step, change: (Int?) -> Unit)`: a field with digits between "less" and "more", each a step, both off at the ends; what's typed is only digits, and a number out of range can't be saved and says the most.
- The page: `SubPage`, 640 dp, pulled down to ask again; the cards in the iPhone's order; loading and "Your goals couldn't load" as Stats has them.
- "This year": the summary, "Set a goal" or "Change"; in December next year's line with its own button, or "Next year" when this year has none. Its sheet: the year (two in December), Books, Pages or Hours, the number, what it counts and "About 2.5 a month.", "Remove goal".
- "Every day": today's ring with what's left, the reading days of the week as seven marks. Its sheet: Pages or Minutes, the number, reading days a week.
- "Goals" at the end of "Daily rings"; on Home the week opens Stats and the goal under it Goals, with "Set a goal" when there is none; "Goals" in Search.

- [ ] Tests first. RED, implement, GREEN, commit.

### Task 5: Finish a book by a day

**Files:** Create `goals/FinishBy.kt`; modify `library/LibraryPicker.kt` (private books too when they're for you alone), `book/{FinishDateSheet,MoreCard,StateCard,BookModel,BookPage}.kt`. Tests `FinishByTest.kt`, `BookPageTest.kt`, `BookModelTest.kt`.

- The card "Finish by": each book with its day, how far it is and "14 pages a day gets you there"; "Pick a book", those you're reading first; "Change", or "Pick your own date" for a club's day.
- The sheet: the day (today to a year on), what that takes and whether it fits, "Remind me if I fall behind" with a line that says where the reminder shows, "Remove the date".
- On a book's page: "Finish by" under More with its day or "Pick a day", for a book you're reading or want to; "120 pages left · 14 pages a day to finish by January 10" where the pace stood.

- [ ] Tests first. RED, implement, GREEN, commit.

### Task 6: Books to read, and reading a little more

**Files:** Create `goals/{ShelfGoal,ShelfGoalSheet,PaceGoal}.kt`. Tests `ShelfGoalTest.kt`, `PaceGoalTest.kt`.

- "Books to read": each shelf with its line, up to eight covers (a check on a finished one, "+4"), how often to finish one, "Change"; "Pick books" or "Add a list".
- Its sheet: which books (your own pick or everything on a shelf without a goal), the new list's name, "Finish by a day", the books with a search from eleven, "Remove the goal" with what stays. With something typed or picked, leaving asks first.
- "Read a little more": how it's going, four weeks as bars with a line at the goal; its sheet with the number and the day; "Set a new goal" once it's reached or over.

- [ ] Tests first. RED, implement, GREEN, commit.

### Task 7: Arrange Home

**Files:** Create `design/Arranged.kt` (from `library/ArrangeShelves.kt`), `home/{HomeCards,ArrangeHome}.kt`; modify `home/HomeScreen.kt`, `library/ArrangeShelves.kt`, `shell/MainScreen.kt`. Tests `HomeCardsTest.kt`, `ArrangeHomeTest.kt`, `HomeScreenTest.kt`; `ArrangeShelves`' own stay green unchanged.

- `HomeCards(backend, copies, userId, notes): ViewModel { order: StateFlow<HomeOrder>; suspend fun load(); suspend fun save(order): Outcome }`, last time's first, asked again with your books.
- The sheet, from "Arrange Home" at the foot of Home: the cards this app has, each with its number, a handle that drags or opens the ways, and a switch; "Back to the usual Home"; Save.
- Home in one column follows the order. From 600 dp the usual order keeps the layout it has; another pairs the cards two to a row, Up next on its own. With Continue reading off, all you're reading is under Also reading. An empty library still starts with "Add your first book".

- [ ] Tests first. RED, implement, GREEN, commit.

### Task 8: The phone, pictures and lists

- [ ] `BookPathTest`: from Home to Goals, a goal set for the year, back on Home with it; a book's day on its page.
- [ ] `GoalsPictures` (the page in Night, Paper, largest text, tablet; each sheet), `HomePictures` (another order, the arrange sheet), looked at beside the iPhone's.
- [ ] `app-features.ts`: `arrange-home`, `goal-year`, `goal-daily`, `goal-books`, `goal-more` `android: true`; `android/README.md`; the choices for Connor.
- [ ] Full Android check, `tsc`, eslint, vitest `src/domain`, unused code. Commit.
