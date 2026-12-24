-- Finish a book by a date
--
-- A reader can give a book on their shelf a day to finish it by. The app works out the pages
-- (or minutes) a day that takes, and can remind them when they fall behind. It is theirs
-- alone: friends and clubs never see it, so it lives in its own table and not on user_books,
-- whose rows friends can read.

create table public.finish_goals (
  user_book_id uuid primary key references public.user_books (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  finish_by date not null,
  remind boolean not null default true,
  -- Where the plan starts: the day the date was picked and how far along the book was. The
  -- trigger fills them in; being behind is measured against the straight line from here.
  set_on date not null default current_date,
  from_percent numeric(5,2) not null default 0,
  reminded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint finish_goals_date check (finish_by between date '2000-01-01' and date '2100-12-31'),
  constraint finish_goals_percent check (from_percent between 0 and 100)
);
create index finish_goals_user_idx on public.finish_goals (user_id, finish_by);

create trigger finish_goals_touch before update on public.finish_goals
  for each row execute function app.touch_updated_at();

/** A new date starts a new plan, from today and from where the reader is now. */
create function app.finish_goals_plan()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.finish_by = old.finish_by and new.user_book_id = old.user_book_id then
    new.set_on := old.set_on;
    new.from_percent := old.from_percent;
    return new;
  end if;
  new.set_on := current_date;
  new.reminded_at := null;
  new.from_percent := coalesce(
    (select ub.progress_percent from public.user_books ub where ub.id = new.user_book_id), 0);
  return new;
end;
$$;
create trigger finish_goals_plan before insert or update on public.finish_goals
  for each row execute function app.finish_goals_plan();

/** Finishing the book, or giving it up, ends the plan: a reread starts without an old date. */
create function app.finish_goals_done()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.finish_goals where user_book_id = new.id;
  return null;
end;
$$;
create trigger user_books_finish_goal_done after update of status on public.user_books
  for each row when (new.status in ('finished', 'did_not_finish') and old.status is distinct from new.status)
  execute function app.finish_goals_done();

alter table public.finish_goals enable row level security;
create policy finish_goals_select_own on public.finish_goals for select to authenticated
  using (user_id = (select auth.uid()));
create policy finish_goals_insert_own on public.finish_goals for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.user_books ub where ub.id = user_book_id and ub.user_id = (select auth.uid()))
  );
create policy finish_goals_update_own on public.finish_goals for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.user_books ub where ub.id = user_book_id and ub.user_id = (select auth.uid()))
  );
create policy finish_goals_delete_own on public.finish_goals for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.finish_goals from anon, authenticated;
grant select, delete on public.finish_goals to authenticated;
grant insert (user_book_id, user_id, finish_by, remind), update (user_book_id, user_id, finish_by, remind)
  on public.finish_goals to authenticated;
grant all on public.finish_goals to service_role;

-- ---------------------------------------------------------------------------
-- Reminders
-- ---------------------------------------------------------------------------

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report',
  'club_invite',
  'duel_challenge', 'duel_accepted', 'duel_result',
  'club_quest',
  'club_goal',
  'feedback',
  'guestbook',
  'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached',
  'buddy_invite', 'buddy_joined', 'buddy_week',
  'finish_behind'
));

/**
 * Tell readers who asked to be reminded that they are more than a day's reading behind on a
 * book they want to finish by a date, at most once every three days. The amount a day is the
 * same sum the apps show (src/domain/finish-by.ts): what is left over the days left, today
 * included, rounded up. Run by pg_cron each morning (13:00 UTC, 8 AM in New York).
 */
create function public.queue_finish_reminders()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_goal record;
  v_count int := 0;
begin
  for v_goal in
    select g.user_book_id, g.user_id, g.finish_by, ub.book_id, b.title,
      (100 - ub.progress_percent) / 100 as share_left,
      (g.finish_by - current_date + 1) as days_left,
      case when ub.format = 'audiobook' then ub.total_seconds end as seconds,
      case when ub.format is distinct from 'audiobook' then coalesce(ub.total_pages, b.page_count) end as pages
    from public.finish_goals g
    join public.user_books ub on ub.id = g.user_book_id
    join public.books b on b.id = ub.book_id
    where g.remind and g.finish_by >= current_date and ub.status in ('reading', 'want_to_read')
      and (g.reminded_at is null or g.reminded_at < now() - interval '70 hours')
      -- The straight line from where they started, less one day's reading of grace.
      and ub.progress_percent < g.from_percent
        + (100 - g.from_percent) * (current_date - g.set_on - 1)::numeric / (g.finish_by - g.set_on + 1)
    for update of g skip locked
  loop
    update public.finish_goals set reminded_at = now() where user_book_id = v_goal.user_book_id;
    perform app.notify(
      v_goal.user_id, 'finish_behind', null, null, v_goal.user_book_id,
      jsonb_build_object(
        'book_id', v_goal.book_id, 'book_title', v_goal.title, 'finish_by', v_goal.finish_by,
        'per_day', case
          when v_goal.pages is not null then greatest(1, ceil(greatest(1, round(v_goal.share_left * v_goal.pages)) / v_goal.days_left))
          when v_goal.seconds is not null then greatest(1, ceil(v_goal.share_left * v_goal.seconds / 60 / v_goal.days_left))
          else greatest(1, ceil(v_goal.share_left * 100 / v_goal.days_left))
        end,
        'per_day_unit', case when v_goal.pages is not null then 'pages' when v_goal.seconds is not null then 'minutes' else 'percent' end
      ),
      'finish_behind:' || v_goal.user_book_id::text
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke execute on function public.queue_finish_reminders() from public, anon, authenticated;
grant execute on function public.queue_finish_reminders() to service_role;

do $$
begin
  perform cron.schedule('aurora-finish-reminders', '0 13 * * *', 'select public.queue_finish_reminders()');
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
