-- Weekly audit 2026-12-13, the four findings that were still open (3, 4, 5, 6).
--
-- 3  "Halfway together" counted every member with the book on their shelf as a reader, so
--    someone who only wants to read it (or gave up on it) kept the club from ever finishing.
-- 4  Editing a comment refreshed its words in notifications people already had, even when the
--    edit moved the comment later in the book than they have read.
-- 5  A push or email that failed to send was never tried again.
-- 6  A meeting set up less than a day ahead sent "new meeting" and then a reminder within
--    the hour.

-- ---------------------------------------------------------------------------
-- 3: Halfway together counts the members who are reading the book, or have finished it
-- ---------------------------------------------------------------------------
-- Want to read and Did not finish are not readers: they neither count toward the quest nor
-- hold it back, and they aren't credited when it is completed.

-- Start the quests a club should have, bring their progress up to date and close the ones
-- that are over. Open quests are re-counted at most once per p_max_age.
create or replace function app.refresh_club_quests(p_club uuid, p_max_age interval default interval '10 minutes')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_members uuid[] := coalesce((select array_agg(m) from app.quest_members(p_club) m), '{}');
  v_count int := cardinality(v_members);
  v_month_start timestamptz := date_trunc('month', now() at time zone 'UTC') at time zone 'UTC';
  v_month_end timestamptz := (date_trunc('month', now() at time zone 'UTC') + interval '1 month') at time zone 'UTC';
  v_from timestamptz;
  v_created timestamptz;
  v_book record;
  q public.club_quests%rowtype;
  v_until timestamptz;
  v_progress int;
  v_participants int;
  v_done boolean;
  v_title text;
begin
  if v_count >= 2 then
    -- This month's pages quest. A club started this month gets a smaller target.
    if not exists (
      select 1 from public.club_quests cq
      where cq.club_id = p_club and cq.kind = 'pages' and cq.month = (v_month_start at time zone 'UTC')::date
    ) then
      select c.created_at into v_created from public.clubs c where c.id = p_club;
      v_from := greatest(v_month_start, date_trunc('day', v_created at time zone 'UTC') at time zone 'UTC');
      insert into public.club_quests (club_id, kind, month, target, starts_at, ends_at)
      values (
        p_club, 'pages', (v_month_start at time zone 'UTC')::date,
        greatest(
          100,
          (round(
            300 * v_count
            * extract(epoch from v_month_end - v_from) / extract(epoch from v_month_end - v_month_start)
            / 50
          ) * 50)::int
        ),
        v_from, v_month_end
      )
      on conflict do nothing;
    end if;

    -- Halfway together, for the current read's next meeting.
    select cb.id as club_book_id, m.id as meeting_id, m.starts_at
    into v_book
    from public.club_books cb
    join public.meetings m on m.club_id = cb.club_id and (m.club_book_id = cb.id or m.club_book_id is null)
    where cb.club_id = p_club and cb.status = 'current' and m.starts_at > now()
    order by m.starts_at
    limit 1;
    if found then
      insert into public.club_quests (club_id, kind, club_book_id, meeting_id, target, starts_at, ends_at)
      values (p_club, 'halfway', v_book.club_book_id, v_book.meeting_id, 50, now(), v_book.starts_at)
      on conflict do nothing;
    end if;
  end if;

  -- A moved meeting moves its quest.
  update public.club_quests cq
  set ends_at = m.starts_at, checked_at = null
  from public.meetings m
  where cq.club_id = p_club and cq.kind = 'halfway' and cq.settled_at is null
    and m.id = cq.meeting_id and m.starts_at <> cq.ends_at and m.starts_at > cq.starts_at;

  for q in
    select * from public.club_quests cq
    where cq.club_id = p_club and cq.settled_at is null
      and (cq.checked_at is null or cq.checked_at < now() - p_max_age or cq.ends_at <= now())
    for update skip locked
  loop
    v_until := least(q.ends_at, now());
    v_done := false;
    if q.kind = 'pages' then
      select coalesce(round(sum(c.pages)), 0)::int into v_progress
      from app.competition_pages(v_members, q.starts_at, v_until, 'UTC') c;
      v_participants := v_count;
      v_done := v_progress >= q.target;
    else
      select count(*)::int, (count(*) filter (where r.passed))::int
      into v_participants, v_progress
      from (
        select
          (ub.status = 'finished' and (ub.finished_on is null or ub.finished_on <= (v_until at time zone 'UTC')::date + 1))
          or exists (
            select 1 from public.progress_events e
            where e.user_book_id = ub.id and e.percent >= q.target and e.created_at <= v_until
              and e.source not in ('goodreads', 'storygraph', 'hardcover')
          ) as passed
        from public.club_books cb
        join public.user_books ub on ub.book_id = cb.book_id and ub.user_id = any (v_members)
        where cb.id = q.club_book_id and ub.status in ('reading', 'finished')
      ) r;
      -- Decided when the meeting starts, not before: someone may still pick the book up.
      v_done := now() >= q.ends_at
        and v_participants >= 2 and v_participants * 2 >= v_count and v_progress = v_participants;
    end if;

    update public.club_quests
    set progress = v_progress,
        participants = v_participants,
        checked_at = now(),
        completed_at = case when v_done then v_until end,
        settled_at = case when v_done or now() >= q.ends_at then now() end
    where id = q.id;

    if v_done then
      if q.kind = 'pages' then
        insert into public.club_quest_members (quest_id, user_id, pages)
        select q.id, c.user_id, round(sum(c.pages))::int
        from app.competition_pages(v_members, q.starts_at, v_until, 'UTC') c
        group by c.user_id
        on conflict do nothing;
      else
        insert into public.club_quest_members (quest_id, user_id)
        select q.id, ub.user_id
        from public.club_books cb
        join public.user_books ub on ub.book_id = cb.book_id and ub.user_id = any (v_members)
        where cb.id = q.club_book_id and ub.status in ('reading', 'finished')
        on conflict do nothing;
      end if;
      select b.title into v_title
      from public.club_books cb join public.books b on b.id = cb.book_id
      where cb.id = q.club_book_id;
      perform app.notify_club_members(
        p_club, 'club_quest', null, q.id,
        jsonb_build_object('quest_id', q.id, 'quest_kind', q.kind, 'target', q.target, 'month', q.month, 'book_title', v_title)
      );
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4: an edited comment never shows people words from further on than they have read
-- ---------------------------------------------------------------------------
-- A comment's place in the book can only move later. When it does, anyone who hasn't read
-- that far loses it from their notifications, exactly as if it had been removed; everyone
-- else gets the new words.

create or replace function app.notify_comment_removed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (new.deleted_at is not null and old.deleted_at is null)
     or (new.hidden_at is not null and old.hidden_at is null) then
    delete from public.notifications
    where data ->> 'comment_id' = new.id::text and coalesce((data ->> 'count')::int, 1) <= 1;
    update public.notifications set data = data - 'snippet' - 'comment_id'
    where data ->> 'comment_id' = new.id::text;
  elsif new.deleted_at is null
        and (new.body, new.anchor_percent, new.anchor_label)
            is distinct from (old.body, old.anchor_percent, old.anchor_label) then
    if new.anchor_percent > old.anchor_percent then
      delete from public.notifications n
      where n.data ->> 'comment_id' = new.id::text and coalesce((n.data ->> 'count')::int, 1) <= 1
        and new.anchor_percent > app.position_of(n.user_id, new.book_id);
      update public.notifications n set data = n.data - 'snippet' - 'comment_id'
      where n.data ->> 'comment_id' = new.id::text
        and new.anchor_percent > app.position_of(n.user_id, new.book_id);
    end if;
    -- Whoever is left can read the comment where it is now.
    update public.notifications n
    set data = n.data || jsonb_build_object(
      'snippet', app.comment_snippet(new.body),
      'anchor_percent', new.anchor_percent,
      'anchor_label', new.anchor_label
    )
    where n.data ->> 'comment_id' = new.id::text;
  end if;
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5: a push or email that failed to send is tried again
-- ---------------------------------------------------------------------------
-- Claiming still marks a notification handled straight away, so two senders never send the
-- same one. When a send fails for a reason that may pass (the push or mail service is down,
-- slow or busy), the sender hands back exactly what is still owed: the email, and the phones
-- that didn't get their push. That part alone is tried again after 5 minutes, then 30
-- minutes, then 3 hours, and then given up. What did arrive is never sent twice.

create table app.notification_retries (
  notification_id uuid primary key references public.notifications (id) on delete cascade,
  -- Failed tries so far.
  attempts smallint not null default 1,
  -- What is still owed.
  email boolean not null default false,
  push_tokens text[] not null default '{}',
  retry_at timestamptz not null
);

alter table app.notification_retries enable row level security;
revoke all on app.notification_retries from public, anon, authenticated;

drop function public.claim_notification_deliveries(int);

/**
 * Claim notifications that haven't been pushed or emailed yet, with what the sender needs
 * about each recipient. Rows older than two days are marked handled without sending.
 * `retry` is null the first time; on a later try it says what is still owed.
 */
create function public.claim_notification_deliveries(p_limit int default 200)
returns table (
  notification jsonb,
  email text,
  settings jsonb,
  filter_profanity boolean,
  unread int,
  devices jsonb,
  retry jsonb
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.notifications o set delivered_at = now()
  where o.delivered_at is null and o.created_at < now() - interval '2 days';

  return query
  with claimed as (
    update public.notifications n set delivered_at = now()
    where n.id in (
      select w.id from public.notifications w
      where w.delivered_at is null
        and not exists (
          select 1 from app.notification_retries r
          where r.notification_id = w.id and r.retry_at > now()
        )
      order by w.created_at
      limit greatest(1, least(p_limit, 500))
      for update of w skip locked
    )
    returning n.*
  )
  select
    to_jsonb(c.*),
    u.email::text,
    jsonb_build_object('notify', coalesce(s.notify, '{}'::jsonb), 'time_zone', s.time_zone),
    coalesce(p.filter_profanity, true),
    (select count(*)::int from public.notifications x where x.user_id = c.user_id and x.read_at is null),
    coalesce(
      (select jsonb_agg(jsonb_build_object('token', d.token, 'environment', d.environment))
       from public.push_devices d where d.user_id = c.user_id),
      '[]'::jsonb
    ),
    (select jsonb_build_object('attempts', r.attempts, 'email', r.email, 'push', to_jsonb(r.push_tokens))
     from app.notification_retries r where r.notification_id = c.id)
  from claimed c
  join auth.users u on u.id = c.user_id
  left join public.profiles p on p.id = c.user_id
  left join public.user_settings s on s.user_id = c.user_id;
end;
$$;

revoke execute on function public.claim_notification_deliveries(int) from public, anon, authenticated;
grant execute on function public.claim_notification_deliveries(int) to service_role;

/**
 * Hand back claimed notifications whose push or email failed, each with what is still owed:
 * [{"id": "<notification>", "email": true, "push": ["<device token>", ...]}].
 * Returns how many will be tried again; after the fourth failed try one is left as it is.
 */
create function public.retry_notification_deliveries(p_items jsonb)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int;
begin
  with items as (
    select distinct on ((i ->> 'id')::uuid)
      (i ->> 'id')::uuid as id,
      coalesce((i ->> 'email')::boolean, false) as email,
      coalesce(
        array(
          select jsonb_array_elements_text(
            case when jsonb_typeof(i -> 'push') = 'array' then i -> 'push' else '[]'::jsonb end
          )
        ),
        '{}'
      ) as push
    from jsonb_array_elements(case when jsonb_typeof(p_items) = 'array' then p_items else '[]'::jsonb end) i
  ),
  owed as (
    insert into app.notification_retries as r (notification_id, email, push_tokens, retry_at)
    select it.id, it.email, it.push, now() + interval '5 minutes'
    from items it
    join public.notifications n on n.id = it.id
    where n.delivered_at is not null and (it.email or cardinality(it.push) > 0)
    on conflict (notification_id) do update set
      attempts = r.attempts + 1,
      email = excluded.email,
      push_tokens = excluded.push_tokens,
      retry_at = now() + case when r.attempts = 1 then interval '30 minutes' else interval '3 hours' end
    returning r.notification_id, r.attempts
  )
  update public.notifications n set delivered_at = null
  from owed o
  where n.id = o.notification_id and o.attempts <= 3;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke execute on function public.retry_notification_deliveries(jsonb) from public, anon, authenticated;
grant execute on function public.retry_notification_deliveries(jsonb) to service_role;

-- Wake the sender when something is waiting: a retry that has come due, or a notification
-- whose first wake-up never arrived (it used to wait for the daily sweep). Does nothing
-- when there is nothing to send.
create function app.wake_waiting_deliveries()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1 from public.notifications n
    where n.delivered_at is null and n.created_at > now() - interval '2 days'
      and not exists (
        select 1 from app.notification_retries r
        where r.notification_id = n.id and r.retry_at > now()
      )
  ) then
    perform app.call_site_job('deliver_url', '{"source":"db"}'::jsonb);
  end if;
end;
$$;

revoke execute on function app.wake_waiting_deliveries() from public, anon, authenticated;

-- Plain Postgres has no pg_cron; that's fine.
do $$
begin
  perform cron.schedule('aurora-notification-retry', '*/10 * * * *', 'select app.wake_waiting_deliveries()');
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;

-- ---------------------------------------------------------------------------
-- 6: a meeting people were just told about isn't followed by a reminder straight away
-- ---------------------------------------------------------------------------
-- The reminder waits until six hours after members last heard about the meeting (when it
-- was made, or when its time or place changed). A meeting that starts sooner than that
-- gets no reminder: the notice they just had is the reminder.

alter table public.meetings add column announced_at timestamptz;

create function app.meetings_announced()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.announced_at := now();
  elsif (new.starts_at, new.location, new.video_url) is distinct from (old.starts_at, old.location, old.video_url) then
    new.announced_at := now();
  elsif current_user = 'authenticated' then
    -- Not for readers to set.
    new.announced_at := old.announced_at;
  end if;
  return new;
end;
$$;

create trigger meetings_announced before insert or update on public.meetings
  for each row execute function app.meetings_announced();

-- Reminders for meetings in the next day, once each. Run by pg_cron (hourly) and by the
-- daily sweep. People who said they can't come aren't reminded.
create or replace function public.queue_meeting_reminders()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_meeting public.meetings;
  v_member record;
  v_count int := 0;
begin
  for v_meeting in
    select * from public.meetings
    where reminded_at is null and starts_at > now() and starts_at <= now() + interval '24 hours'
      and (announced_at is null or announced_at <= now() - interval '6 hours')
    for update skip locked
  loop
    update public.meetings set reminded_at = now() where id = v_meeting.id;
    for v_member in
      select m.user_id from public.club_memberships m
      where m.club_id = v_meeting.club_id
        and not exists (
          select 1 from public.meeting_rsvps r
          where r.meeting_id = v_meeting.id and r.user_id = m.user_id and r.response = 'not_going'
        )
    loop
      perform app.notify(v_member.user_id, 'meeting_reminder', null, v_meeting.club_id, v_meeting.id, app.meeting_data(v_meeting));
      v_count := v_count + 1;
    end loop;
  end loop;
  return v_count;
end;
$$;
