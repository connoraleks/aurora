-- Bigger, scheduled buddy reads (thread "Make buddy reads bigger and scheduled", 2026-12-19;
-- win 4 of the Apple Books and rivals research).
--
--   * DATES: a buddy read can have a start and a finish-by date.
--   * SCHEDULE: hosts split the book into weeks ("Chapters 1-6 by Jan 11"). The apps work
--     out the split from the book's chapters, pages or percent; the database stores it and,
--     on the morning each week starts, reminds the readers who aren't there yet.
--   * CO-HOSTS: whoever starts a read is its host. Hosts and co-hosts set the dates and the
--     schedule, name co-hosts and can take someone out of the read. When the host leaves,
--     a co-host (or the longest-standing reader) takes over.
--   * RATINGS HIDDEN UNTIL YOU FINISH: inside a buddy read you see a buddy's rating of the
--     book only once you've finished it too. The book page hides your buddies' ratings the
--     same way while the read is running.
--   * BIGGER: up to 20 readers instead of 6. Bigger groups are what clubs are for.

-- ---------------------------------------------------------------------------
-- Dates, roles, weeks
-- ---------------------------------------------------------------------------

alter table public.buddy_reads
  add column starts_on date,
  add column ends_on date,
  add constraint buddy_reads_dates check (
    ends_on is null or starts_on is null or (ends_on >= starts_on and ends_on - starts_on <= 366)
  );

alter table public.buddy_read_members
  add column role text not null default 'reader',
  add constraint buddy_read_members_role check (role in ('host', 'cohost', 'reader'));

-- 'removed': a host took them out. Unlike 'left', nobody can invite them back in.
alter table public.buddy_read_members drop constraint buddy_read_members_status;
alter table public.buddy_read_members add constraint buddy_read_members_status
  check (status in ('invited', 'joined', 'declined', 'left', 'removed'));

-- Every running read gets a host: its starter while they're in it, else whoever joined first.
update public.buddy_read_members m set role = 'host'
from (
  select distinct on (m2.buddy_read_id) m2.buddy_read_id, m2.user_id
  from public.buddy_read_members m2
  join public.buddy_reads br on br.id = m2.buddy_read_id
  where m2.status = 'joined'
  order by m2.buddy_read_id, (m2.user_id = br.created_by) desc, coalesce(m2.responded_at, m2.created_at)
) h
where m.buddy_read_id = h.buddy_read_id and m.user_id = h.user_id;

create table public.buddy_read_weeks (
  buddy_read_id uuid not null references public.buddy_reads (id) on delete cascade,
  idx smallint not null,
  starts_on date not null,
  ends_on date not null,
  -- "Chapters 1-6", "Pages 1-84", "To 25%".
  label text not null,
  -- Where readers should be by the end of the week, as a percent of the book.
  to_percent numeric(5, 2) not null,
  -- When this week's reminder went out (or was skipped because the week had begun).
  reminded_at timestamptz,
  primary key (buddy_read_id, idx),
  constraint buddy_read_weeks_idx check (idx between 0 and 51),
  constraint buddy_read_weeks_dates check (ends_on >= starts_on),
  constraint buddy_read_weeks_label check (char_length(label) between 1 and 80 and label = btrim(label)),
  constraint buddy_read_weeks_percent check (to_percent between 0 and 100)
);

alter table public.buddy_read_weeks enable row level security;

-- Read-only to the people in the read; set_buddy_read_schedule() writes it.
create policy buddy_read_weeks_select on public.buddy_read_weeks for select to authenticated
  using (app.in_buddy_read(buddy_read_id));

grant select on public.buddy_read_weeks to authenticated;
grant all on public.buddy_read_weeks to service_role;

/** Is the signed-in reader a host or co-host of this running buddy read? */
create function app.is_buddy_host(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.buddy_read_members m
    join public.buddy_reads br on br.id = m.buddy_read_id
    where m.buddy_read_id = p_id and m.user_id = auth.uid() and m.status = 'joined'
      and m.role in ('host', 'cohost') and br.ended_at is null
  );
$$;

revoke execute on function app.is_buddy_host(uuid) from public, anon;
grant execute on function app.is_buddy_host(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Twenty readers
-- ---------------------------------------------------------------------------

/** Invite friends into a buddy read the caller has joined. Twenty readers at most. */
create or replace function app.buddy_invite(p_id uuid, p_friends uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_friend uuid;
  v_book public.books;
begin
  select b.* into v_book from public.buddy_reads br join public.books b on b.id = br.book_id where br.id = p_id;
  for v_friend in select distinct f from unnest(coalesce(p_friends, '{}')) f where f is not null and f <> auth.uid() loop
    if not app.are_friends(auth.uid(), v_friend) or app.is_blocked_pair(auth.uid(), v_friend) then
      raise exception 'not_friends' using errcode = '42501', hint = 'You can only invite friends.';
    end if;
    if (select count(*) from public.buddy_read_members m
        where m.buddy_read_id = p_id and m.status in ('invited', 'joined') and m.user_id <> v_friend) >= 20 then
      raise exception 'buddy_read_full' using errcode = 'P0001', hint = 'A buddy read holds 20 readers. For a bigger group, start a club.';
    end if;
    -- Someone a host took out stays out ('removed' is left alone here).
    insert into public.buddy_read_members (buddy_read_id, user_id, status, invited_by)
    values (p_id, v_friend, 'invited', auth.uid())
    on conflict (buddy_read_id, user_id) do update
      set status = 'invited', role = 'reader', invited_by = auth.uid(), created_at = now(), responded_at = null
      where public.buddy_read_members.status in ('declined', 'left');
    if found then
      begin
        perform app.notify(
          v_friend, 'buddy_invite', auth.uid(), null, p_id,
          jsonb_build_object('book_id', v_book.id, 'book_title', v_book.title), null
        );
      exception when others then
        raise warning 'buddy invite notification failed: %', sqlerrm;
      end;
    end if;
  end loop;
end;
$$;

revoke execute on function app.buddy_invite(uuid, uuid[]) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Starting one, with dates
-- ---------------------------------------------------------------------------

drop function public.start_buddy_read(uuid, uuid[]);

/** Start reading a book with up to 19 friends, optionally between two dates. Returns its id. */
create function public.start_buddy_read(p_book uuid, p_friends uuid[], p_starts_on date default null, p_ends_on date default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if coalesce(array_length(p_friends, 1), 0) = 0 then
    raise exception 'buddy_read_alone' using errcode = 'P0001', hint = 'Pick at least one friend.';
  end if;
  if not exists (select 1 from public.books where id = p_book) then
    raise exception 'unknown book' using errcode = '23503';
  end if;
  if p_starts_on is not null and p_ends_on is not null and (p_ends_on < p_starts_on or p_ends_on - p_starts_on > 366) then
    raise exception 'buddy_read_dates' using errcode = 'P0001', hint = 'Finish after the start, within a year.';
  end if;
  if (select count(*) from public.buddy_read_members m
      join public.buddy_reads br on br.id = m.buddy_read_id
      where m.user_id = auth.uid() and m.status = 'joined' and br.ended_at is null) >= 10 then
    raise exception 'buddy_read_limit' using errcode = 'P0001', hint = 'You can be in ten buddy reads at once.';
  end if;
  insert into public.buddy_reads (book_id, created_by, starts_on, ends_on)
  values (p_book, auth.uid(), p_starts_on, p_ends_on) returning id into v_id;
  insert into public.buddy_read_members (buddy_read_id, user_id, status, role, responded_at)
  values (v_id, auth.uid(), 'joined', 'host', now());
  perform app.buddy_invite(v_id, p_friends);
  return v_id;
end;
$$;

revoke execute on function public.start_buddy_read(uuid, uuid[], date, date) from public, anon;
grant execute on function public.start_buddy_read(uuid, uuid[], date, date) to authenticated;

-- ---------------------------------------------------------------------------
-- Dates and the weekly schedule
-- ---------------------------------------------------------------------------

/**
 * Hosts set (or clear) a read's dates and its weeks, all at once.
 *   p_weeks: [{ "label": "Chapters 1-6", "to_percent": 25, "starts_on": "2027-01-05",
 *               "ends_on": "2027-01-11" }, ...] in order; [] for no schedule.
 * Weeks need both dates, stay inside them, don't overlap and never go backwards in the book.
 * A week that has already begun counts as reminded, so saving never sends a burst of
 * reminders for the past; one whose dates didn't change keeps its reminder state.
 */
create function public.set_buddy_read_schedule(p_id uuid, p_starts_on date, p_ends_on date, p_weeks jsonb default '[]'::jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_weeks jsonb := coalesce(p_weeks, '[]'::jsonb);
  v_week jsonb;
  v_i int := 0;
  v_label text;
  v_pct numeric;
  v_from date;
  v_to date;
  v_prev_pct numeric := 0;
  v_prev_to date;
  v_rows jsonb := '[]'::jsonb;
begin
  if not app.is_buddy_host(p_id) then
    raise exception 'not_host' using errcode = '42501', hint = 'Only hosts can change the schedule.';
  end if;
  if p_starts_on is not null and p_ends_on is not null and (p_ends_on < p_starts_on or p_ends_on - p_starts_on > 366) then
    raise exception 'buddy_read_dates' using errcode = 'P0001', hint = 'Finish after the start, within a year.';
  end if;
  if jsonb_typeof(v_weeks) <> 'array' or jsonb_array_length(v_weeks) > 52 then
    raise exception 'buddy_schedule_invalid' using errcode = 'P0001', hint = 'A schedule has at most 52 weeks.';
  end if;
  if jsonb_array_length(v_weeks) > 0 and (p_starts_on is null or p_ends_on is null) then
    raise exception 'buddy_schedule_invalid' using errcode = 'P0001', hint = 'Pick a start and a finish date first.';
  end if;

  for v_week in select value from jsonb_array_elements(v_weeks) loop
    begin
      v_label := btrim(v_week ->> 'label');
      v_pct := round((v_week ->> 'to_percent')::numeric, 2);
      v_from := (v_week ->> 'starts_on')::date;
      v_to := (v_week ->> 'ends_on')::date;
    exception when others then
      raise exception 'buddy_schedule_invalid' using errcode = 'P0001', hint = 'A week is missing its dates or place.';
    end;
    if v_label is null or char_length(v_label) not between 1 and 80
      or v_pct is null or v_pct not between 0 and 100 or v_pct < v_prev_pct
      or v_from is null or v_to is null or v_to < v_from
      or v_from < p_starts_on or v_to > p_ends_on
      or (v_prev_to is not null and v_from <= v_prev_to) then
      raise exception 'buddy_schedule_invalid' using errcode = 'P0001', hint = 'Weeks go in order, inside the dates.';
    end if;
    v_rows := v_rows || jsonb_build_array(jsonb_build_object(
      'idx', v_i, 'starts_on', v_from, 'ends_on', v_to, 'label', v_label, 'to_percent', v_pct
    ));
    v_i := v_i + 1;
    v_prev_pct := v_pct;
    v_prev_to := v_to;
  end loop;

  update public.buddy_reads set starts_on = p_starts_on, ends_on = p_ends_on where id = p_id;

  -- Swap the weeks, keeping what was already sent.
  with old as (
    delete from public.buddy_read_weeks where buddy_read_id = p_id
    returning idx, starts_on, reminded_at
  )
  insert into public.buddy_read_weeks (buddy_read_id, idx, starts_on, ends_on, label, to_percent, reminded_at)
  select p_id, w.idx, w.starts_on, w.ends_on, w.label, w.to_percent,
    case
      when o.reminded_at is not null and o.starts_on = w.starts_on then o.reminded_at
      when w.starts_on < current_date then now()
    end
  from jsonb_to_recordset(v_rows) as w (idx smallint, starts_on date, ends_on date, label text, to_percent numeric)
  left join old o on o.idx = w.idx;
end;
$$;

revoke execute on function public.set_buddy_read_schedule(uuid, date, date, jsonb) from public, anon;
grant execute on function public.set_buddy_read_schedule(uuid, date, date, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- Co-hosts and taking someone out
-- ---------------------------------------------------------------------------

/** Hosts make a reader a co-host, or a co-host a reader again. The host stays the host. */
create function public.set_buddy_cohost(p_id uuid, p_user uuid, p_cohost boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not app.is_buddy_host(p_id) then
    raise exception 'not_host' using errcode = '42501', hint = 'Only hosts can name co-hosts.';
  end if;
  update public.buddy_read_members
  set role = case when p_cohost then 'cohost' else 'reader' end
  where buddy_read_id = p_id and user_id = p_user and status = 'joined' and role <> 'host';
  if not found then
    raise exception 'not in that buddy read' using errcode = '42501';
  end if;
end;
$$;

/** Hosts take a reader (or an open invitation) out. They can't be invited back. */
create function public.remove_from_buddy_read(p_id uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not app.is_buddy_host(p_id) then
    raise exception 'not_host' using errcode = '42501', hint = 'Only hosts can take someone out.';
  end if;
  if p_user = auth.uid() then
    raise exception 'not in that buddy read' using errcode = '42501', hint = 'Leave instead.';
  end if;
  update public.buddy_read_members
  set status = 'removed', role = 'reader', responded_at = now()
  where buddy_read_id = p_id and user_id = p_user and status in ('invited', 'joined') and role <> 'host';
  if not found then
    raise exception 'not in that buddy read' using errcode = '42501';
  end if;
  update public.notifications set read_at = coalesce(read_at, now())
  where user_id = p_user and kind like 'buddy_%' and subject_id = p_id;
end;
$$;

revoke execute on function public.set_buddy_cohost(uuid, uuid, boolean) from public, anon;
revoke execute on function public.remove_from_buddy_read(uuid, uuid) from public, anon;
grant execute on function public.set_buddy_cohost(uuid, uuid, boolean) to authenticated;
grant execute on function public.remove_from_buddy_read(uuid, uuid) to authenticated;

/** Step out of a buddy read (or turn down an invitation). A leaving host hands over first. */
create or replace function public.leave_buddy_read(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_was_host boolean;
begin
  select role = 'host' and status = 'joined' into v_was_host
  from public.buddy_read_members where buddy_read_id = p_id and user_id = auth.uid();
  update public.buddy_read_members
  set status = case when status = 'invited' then 'declined' else 'left' end, role = 'reader', responded_at = now()
  where buddy_read_id = p_id and user_id = auth.uid() and status in ('invited', 'joined');
  if not found then
    raise exception 'not in that buddy read' using errcode = '42501';
  end if;
  update public.notifications set read_at = coalesce(read_at, now())
  where user_id = auth.uid() and kind = 'buddy_invite' and subject_id = p_id;
  if coalesce(v_was_host, false) then
    -- A co-host first, then whoever has been in it longest.
    update public.buddy_read_members m set role = 'host'
    where m.buddy_read_id = p_id and m.user_id = (
      select n.user_id from public.buddy_read_members n
      where n.buddy_read_id = p_id and n.status = 'joined'
      order by (n.role = 'cohost') desc, coalesce(n.responded_at, n.created_at), n.user_id
      limit 1
    );
  end if;
  update public.buddy_reads br set ended_at = now()
  where br.id = p_id and br.ended_at is null
    and not exists (
      select 1 from public.buddy_read_members m where m.buddy_read_id = p_id and m.status = 'joined'
    );
end;
$$;

-- ---------------------------------------------------------------------------
-- What the apps see
-- ---------------------------------------------------------------------------

/**
 * One buddy read as the caller may see it: the book, dates, weeks, who is in it and, between
 * readers who have both joined, how far each has read. A buddy's rating of the book shows
 * only once the caller has finished it too ("rated" says one is waiting). Null when the
 * caller isn't invited or in it.
 */
create or replace function app.buddy_read_json(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', br.id,
    'created_at', br.created_at,
    'ended', br.ended_at is not null,
    'starts_on', br.starts_on,
    'ends_on', br.ends_on,
    'my_status', me.status,
    'my_role', me.role,
    'invited_by', (select app.display_name_of(me.invited_by)),
    'book', jsonb_build_object(
      'id', b.id, 'title', b.title, 'authors', b.authors,
      'cover_url', coalesce(
        (select ub.cover_url from public.user_books ub where ub.user_id = auth.uid() and ub.book_id = b.id),
        b.cover_url
      )
    ),
    'weeks', coalesce((
      select jsonb_agg(jsonb_build_object(
        'idx', w.idx, 'starts_on', w.starts_on, 'ends_on', w.ends_on, 'label', w.label, 'to_percent', w.to_percent
      ) order by w.idx)
      from public.buddy_read_weeks w where w.buddy_read_id = br.id
    ), '[]'::jsonb),
    'members', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url,
          'status', m.status,
          'role', m.role,
          -- Progress is shared between readers who have both joined, and with nobody else. A
          -- reader who made the book private shows no place or rating to the others.
          'percent', case when both_in and not hid then pos end,
          'rated', both_in and not hid and pos >= 100 and rating is not null,
          'rating', case when both_in and not hid and rating is not null and (m.user_id = auth.uid() or my_pos >= 100) then rating end
        )
        order by (m.user_id = auth.uid()) desc, (m.status = 'joined') desc, p.display_name
      )
      from public.buddy_read_members m
      join public.profiles p on p.id = m.user_id
      cross join lateral (
        select me.status = 'joined' and m.status = 'joined' as both_in,
          m.user_id <> auth.uid() and app.keeps_private(m.user_id, br.book_id) as hid,
          coalesce(app.reader_position(m.user_id, br.book_id), 0) as pos,
          coalesce(app.reader_position(auth.uid(), br.book_id), 0) as my_pos,
          (select max(ub.rating)::int from public.user_books ub join public.books bb on bb.id = ub.book_id
           where ub.user_id = m.user_id and ub.status = 'finished'
             and (ub.book_id = br.book_id or app.book_key(ub.book_id) = app.book_key(br.book_id))) as rating
      ) x
      where m.buddy_read_id = br.id and m.status in ('invited', 'joined')
        and not app.is_blocked_pair(auth.uid(), m.user_id)
    ), '[]'::jsonb)
  )
  from public.buddy_reads br
  join public.books b on b.id = br.book_id
  join public.buddy_read_members me
    on me.buddy_read_id = br.id and me.user_id = auth.uid() and me.status in ('invited', 'joined')
  where br.id = p_id;
$$;

revoke execute on function app.buddy_read_json(uuid) from public, anon, authenticated;

/**
 * Friends and clubmates who have this book, never a private copy (as in the private books
 * migration). While the caller is in a running buddy read of it and hasn't finished, their
 * buddies' ratings stay hidden.
 */
create or replace function public.book_people(p_book uuid)
returns table (
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  status public.shelf_status,
  progress_percent numeric,
  format public.reading_format,
  rating int,
  is_friend boolean,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  with target as (
    select app.book_match_key(b.open_library_id, b.title, b.authors) as k
    from public.books b
    where b.id = p_book
  ),
  mine as (
    select ub.user_id, ub.status, ub.progress_percent, ub.format, ub.rating, ub.updated_at, ub.book_id
    from public.user_books ub
    where auth.uid() is not null
      and ub.user_id <> auth.uid()
      and not ub.private
      and ub.user_id in (select app.visible_readers())
      and (app.are_friends(auth.uid(), ub.user_id) or app.shares_club(auth.uid(), ub.user_id))
  ),
  rows as (
    select distinct on (m.user_id) m.*
    from mine m
    join public.books b on b.id = m.book_id
    where m.book_id = p_book
       or app.book_match_key(b.open_library_id, b.title, b.authors) = (select k from target)
    -- One row per person: the copy they have got furthest with.
    order by m.user_id, (m.status = 'finished') desc, m.progress_percent desc, m.updated_at desc
  ),
  me as (
    select coalesce(app.reader_position(auth.uid(), p_book), 0) >= 100 as finished
  )
  select r.user_id, p.username, p.display_name, p.avatar_url, r.status,
    case when r.status = 'finished' then 100 else r.progress_percent end,
    r.format,
    case
      when r.rating is not null and not (select finished from me) and app.shares_buddy_read(auth.uid(), r.user_id, p_book) then null
      else r.rating::int
    end,
    app.are_friends(auth.uid(), r.user_id), r.updated_at
  from rows r
  join public.profiles p on p.id = r.user_id
  order by r.updated_at desc
  limit 60;
$$;

-- ---------------------------------------------------------------------------
-- Weekly reminders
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
  'buddy_invite', 'buddy_joined', 'buddy_week'
));

/**
 * On the day a week starts, tell each reader in the read what it covers and when it ends,
 * once. Readers already past the week's spot (or finished) aren't told. Run by pg_cron each
 * morning (13:00 UTC, 8 AM in New York).
 */
create function public.queue_buddy_read_reminders()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_week record;
  v_member uuid;
  v_count int := 0;
begin
  for v_week in
    select w.buddy_read_id, w.idx, w.label, w.ends_on, w.to_percent, br.book_id, b.title,
      (select count(*) from public.buddy_read_weeks a where a.buddy_read_id = w.buddy_read_id) as total
    from public.buddy_read_weeks w
    join public.buddy_reads br on br.id = w.buddy_read_id
    join public.books b on b.id = br.book_id
    where br.ended_at is null and w.reminded_at is null
      and w.starts_on <= current_date and w.ends_on >= current_date
    for update of w skip locked
  loop
    update public.buddy_read_weeks set reminded_at = now()
    where buddy_read_id = v_week.buddy_read_id and idx = v_week.idx;
    for v_member in
      select m.user_id from public.buddy_read_members m
      where m.buddy_read_id = v_week.buddy_read_id and m.status = 'joined'
        and coalesce(app.reader_position(m.user_id, v_week.book_id), 0) < least(v_week.to_percent, 100)
    loop
      perform app.notify(
        v_member, 'buddy_week', null, null, v_week.buddy_read_id,
        jsonb_build_object(
          'book_id', v_week.book_id, 'book_title', v_week.title, 'label', v_week.label,
          'week', v_week.idx + 1, 'weeks', v_week.total, 'ends_on', v_week.ends_on
        ),
        'buddy_week:' || v_week.buddy_read_id::text
      );
      v_count := v_count + 1;
    end loop;
  end loop;
  return v_count;
end;
$$;

revoke execute on function public.queue_buddy_read_reminders() from public, anon, authenticated;
grant execute on function public.queue_buddy_read_reminders() to service_role;

do $$
begin
  perform cron.schedule('aurora-buddy-read-reminders', '0 13 * * *', 'select public.queue_buddy_read_reminders()');
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
