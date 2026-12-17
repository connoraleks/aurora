-- Growth, part 3 of the plan: learn where new readers come from, and nudge them to bring
-- their people.
--
-- signup_answers holds two private things per reader:
--   * heard_from: the one-tap, skippable "How did you hear about Book Worms?" on Make it
--     yours (web /welcome, iPhone WelcomeView). Fixed choices only, never typed text.
--     Null means they skipped it (or signed up before it was asked).
--   * invite_prompt_done_at: when they put away Home's "Invite a friend or your club" card
--     (closed it, or used one of its buttons), so it stays away on every device.
-- Nobody else can read either: not friends, not clubmates. Counts for the team come from the
-- SQL editor as the service role (see docs/growth.md).

create table public.signup_answers (
  user_id uuid primary key default auth.uid() references public.profiles (id) on delete cascade,
  heard_from text,
  answered_at timestamptz,
  invite_prompt_done_at timestamptz,
  created_at timestamptz not null default now(),
  constraint signup_answers_heard_from check (
    heard_from is null or heard_from in ('friend', 'club', 'app_store', 'social', 'reddit', 'search', 'other')
  )
);

alter table public.signup_answers enable row level security;

create policy signup_answers_select_own on public.signup_answers for select to authenticated
  using (user_id = (select auth.uid()));
create policy signup_answers_insert_own on public.signup_answers for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy signup_answers_update_own on public.signup_answers for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

grant select, insert, update on public.signup_answers to authenticated;
grant all on public.signup_answers to service_role;

-- Whether Home shows "Invite a friend or your club": once the reader has logged any reading,
-- until they put the card away. (Home also hides it once they have a friend and a club; the
-- apps already know those.) One round trip for both questions, used by web and iPhone.
create function public.invite_prompt_state()
returns table (has_logged boolean, done boolean)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    exists (select 1 from public.progress_events e where e.user_id = (select auth.uid())),
    coalesce(
      (select a.invite_prompt_done_at is not null from public.signup_answers a where a.user_id = (select auth.uid())),
      false
    );
$$;

revoke execute on function public.invite_prompt_state() from public, anon;
grant execute on function public.invite_prompt_state() to authenticated;
