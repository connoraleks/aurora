# Growth signals: where readers come from, and the invite nudge

## "How did you hear about Book Worms?"

Asked once on Set up your profile (web `/welcome`, iPhone `WelcomeView`), under the name and username.
One tap, fine to skip. Fixed choices only (`src/domain/signup-answers.ts`, mirrored in
`ios/Aurora/Auth/HeardFrom.swift`; a unit test keeps the two and the database check in step):
A friend, My book club, App Store, Social media, Reddit, Web search, Somewhere else.

Stored in `public.signup_answers.heard_from`, private to the reader (not even friends can read
it). Accounts made before this shipped have no row. It sends no usage-stats signal, because the
database already records it.

To see the answers, run this in the Supabase SQL editor (it runs as the service role):

```sql
select coalesce(a.heard_from, 'skipped') as heard_from, count(*) as readers
from public.profiles p
left join public.signup_answers a on a.user_id = p.id
where p.onboarded_at >= '2026-12-17'
group by 1
order by 2 desc;
```

Change the date to when the build with the question reached readers (the website gets it on
merge; the iPhone app with its next release).

## "Invite a friend or your club" on Home

Shown on Home (web and iPhone) once the reader has logged any reading, until they close it, and
never once they already have a friend and a club (`showsInvitePrompt`). While it shows, it takes
the place of Getting started, which comes back after it's closed.

- Invite a friend: shares the reader's profile link (`/people/<username>`), like Find people's
  "Invite a friend".
- Club button: "Invite your club" opens the smallest club they run with Invite people showing;
  "Start a club" if they're in no club; no club button if they're only a member somewhere.
- Closing it saves `signup_answers.invite_prompt_done_at`, so it stays closed on every device.
  `invite_prompt_state()` answers both "logged anything?" and "closed it?" in one call.

## "Fill your 2027 shelf" on Home

- Shows in December (for the coming year) and January, on web and iPhone, to readers with a book in
  their library and no goal for that year, right under Continue reading. The App Store event "Set your
  2027 reading goal" isn't linked to it. Connor picked this look from three on 2027-01-02, because the
  first card (a title, a line of text and a button) was "a bit lackluster".
- Picking a number stands that many books on a wooden shelf. It starts at one that asks for no fewer
  than the reader finished last year, offers that count ("like 2026") beside 12, 24 and 52, and says how
  often that is. Pages or hours open the usual goal form.
- Once set, a goal in books stays on the card until the reader leaves Home: a spot on the shelf for each
  book, filled by what's finished and by the book being read. A goal in pages or hours is on This week.
- One rule for both apps: `goalPromptYear` in `src/domain/stats.ts`. `/api/v1/stats` sends the year as
  `goalPrompt` and last year's count as `finishedLastYear`. The card's words, picks and drawing are in
  `src/domain/goal-shelf.ts` = `ios/Aurora/Domain/GoalShelf.swift`, tested against the same answers.
- It takes the place of the invite card and Getting started until a goal is set or it's closed, and
  This week leaves out its own "Set a goal" meanwhile.
- Closing it saves the year in `signup_answers.goal_prompt_closed_for`: closed on every device, and
  asked again for the next year.
- Android still has the first card (`goal-shelf` in `src/domain/app-features.ts`).
