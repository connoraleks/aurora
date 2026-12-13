-- Notifications: an in-app list with unread badges (web and iPhone), iPhone push and email.
--
-- Triggers write one row per recipient into public.notifications when something happens that
-- they'd want to hear about: a reply, a new post in a club discussion, a friend request, a
-- meeting, a vote or poll, a new club read, a cheer. Rows hold structured data (names, titles,
-- a snippet); each client turns them into words, so push and email can use the reader's own
-- time zone and profanity filter.
--
-- Spoilers: a discussion notification is only written for members who can already see that
-- comment (its anchor is at or behind their position), so a snippet never runs ahead of them.
-- Hiding or deleting a comment removes its snippet from notifications.
--
-- Noise: posts in the same discussion, cheers, and new members of a club fold into one unread
-- notification ("Ana and 2 others posted in Dune") instead of a pile, and only the first one
-- is pushed or emailed until it's read.
--
-- Delivery: the website's /api/v1/notifications/deliver claims undelivered rows with the
-- service role and sends push (APNs) and email (Resend) according to each reader's settings.
-- A trigger wakes it through pg_net right after rows are written; a cron sweep catches anything
-- a wake missed and sends meeting reminders.

-- ---------------------------------------------------------------------------
-- Settings: which notifications go to push and email, and the reader's time zone
-- ---------------------------------------------------------------------------

alter table public.user_settings
  -- {"replies": {"push": true, "email": false}, ...}; missing keys use the defaults in
  -- src/domain/notifications.ts (mirrored in the iPhone app).
  add column notify jsonb not null default '{}'::jsonb,
  -- IANA zone, kept current by the website and the app. Used to write meeting times in push and email.
  add column time_zone text,
  add constraint user_settings_notify_object check (jsonb_typeof(notify) = 'object'),
  add constraint user_settings_time_zone_length check (time_zone is null or char_length(time_zone) between 1 and 64);

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null,
  actor_id uuid references public.profiles (id) on delete set null,
  club_id uuid references public.clubs (id) on delete cascade,
  -- The comment, meeting, friendship, round, poll, club book or progress event it's about.
  subject_id uuid,
  -- Unread notifications with the same key fold into one.
  group_key text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  read_at timestamptz,
  -- Set when push/email delivery has been handled (sent, skipped or not wanted).
  delivered_at timestamptz,
  constraint notifications_kind check (kind in (
    'friend_request', 'friend_accepted',
    'reply', 'discussion',
    'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
    'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
    'cheer'
  )),
  constraint notifications_data_object check (jsonb_typeof(data) = 'object')
);

create index notifications_user_idx on public.notifications (user_id, updated_at desc);
create index notifications_unread_idx on public.notifications (user_id) where read_at is null;
create index notifications_undelivered_idx on public.notifications (created_at) where delivered_at is null;
create index notifications_subject_idx on public.notifications (subject_id);
create unique index notifications_group_key on public.notifications (user_id, group_key)
  where read_at is null and group_key is not null;

-- Which settings group a kind belongs to (the toggles in Settings → Notifications).
create function app.notification_category(p_kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind = 'reply' then 'replies'
    when p_kind = 'discussion' then 'discussion'
    when p_kind like 'meeting_%' then 'meetings'
    when p_kind in ('friend_request', 'friend_accepted') then 'friends'
    when p_kind = 'cheer' then 'cheers'
    else 'clubs'
  end;
$$;

-- A reader's position in a book (what app.viewer_position gives the signed-in user).
create function app.position_of(p_user uuid, p_book uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select case when not ub.spoiler_shield or ub.status = 'finished' then 100 else ub.progress_percent end
      from public.user_books ub
      where ub.user_id = p_user and ub.book_id = p_book
    ),
    0
  );
$$;

create function app.display_name_of(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select display_name from public.profiles where id = p_user;
$$;

/**
 * Write (or fold into) one notification. Skips notifying yourself and anyone across a block.
 * With a group key, an unread notification with the same key is updated instead: its count
 * goes up, the newest actor and data win, and it isn't pushed again.
 */
create function app.notify(
  p_user uuid,
  p_kind text,
  p_actor uuid,
  p_club uuid,
  p_subject uuid,
  p_data jsonb,
  p_group text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_data jsonb := coalesce(p_data, '{}'::jsonb);
begin
  if p_user is null or p_user = p_actor then
    return;
  end if;
  if p_actor is not null and app.is_blocked_pair(p_user, p_actor) then
    return;
  end if;
  if p_actor is not null then
    v_data := v_data || jsonb_build_object('actor_name', app.display_name_of(p_actor));
  end if;
  v_data := v_data || jsonb_build_object(
    'count', 1,
    'actor_ids', case when p_actor is null then '[]'::jsonb else jsonb_build_array(p_actor::text) end
  );

  insert into public.notifications as n (user_id, kind, actor_id, club_id, subject_id, group_key, data)
  values (p_user, p_kind, p_actor, p_club, p_subject, p_group, v_data)
  on conflict (user_id, group_key) where read_at is null and group_key is not null
  do update set
    actor_id = excluded.actor_id,
    subject_id = excluded.subject_id,
    updated_at = now(),
    data = n.data || excluded.data || jsonb_build_object(
      'count', coalesce((n.data ->> 'count')::int, 1) + 1,
      'actor_ids', case
        when p_actor is null or coalesce(n.data -> 'actor_ids', '[]'::jsonb) ? p_actor::text
          then coalesce(n.data -> 'actor_ids', '[]'::jsonb)
        else coalesce(n.data -> 'actor_ids', '[]'::jsonb) || jsonb_build_array(p_actor::text)
      end
    );
end;
$$;

revoke execute on function app.notify(uuid, text, uuid, uuid, uuid, jsonb, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Friends
-- ---------------------------------------------------------------------------

create function app.notify_friendships()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.status = 'pending' then
      perform app.notify(
        new.addressee_id, 'friend_request', new.requester_id, null, new.id,
        jsonb_build_object('username', (select username from public.profiles where id = new.requester_id))
      );
    end if;
  elsif tg_op = 'UPDATE' then
    if old.status = 'pending' and new.status = 'accepted' then
      perform app.notify(
        new.requester_id, 'friend_accepted', new.addressee_id, null, new.id,
        jsonb_build_object('username', (select username from public.profiles where id = new.addressee_id))
      );
      -- The request has been dealt with.
      update public.notifications set read_at = coalesce(read_at, now())
      where subject_id = new.id and kind = 'friend_request';
    end if;
  elsif tg_op = 'DELETE' then
    -- Declined or cancelled: the request disappears from the addressee's list.
    delete from public.notifications where subject_id = old.id and kind = 'friend_request';
  end if;
  return null;
end;
$$;

create trigger friendships_notify after insert or update or delete on public.friendships
  for each row execute function app.notify_friendships();

-- ---------------------------------------------------------------------------
-- Discussion (spoiler-safe)
-- ---------------------------------------------------------------------------

create function app.comment_snippet(p_body text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when char_length(b) > 140 then left(b, 139) || '…'
    else b
  end
  from (select regexp_replace(trim(p_body), '\s+', ' ', 'g') as b) t;
$$;

create function app.notify_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent_author uuid;
  v_data jsonb;
  v_member record;
begin
  if new.deleted_at is not null or new.hidden_at is not null then
    return null;
  end if;

  if new.parent_id is not null then
    select author_id into v_parent_author from public.comments where id = new.parent_id;
  end if;

  v_data := jsonb_build_object(
    'club_name', (select name from public.clubs where id = new.club_id),
    'book_title', (select title from public.books where id = new.book_id),
    'book_id', new.book_id,
    'club_book_id', new.club_book_id,
    'comment_id', new.id,
    'anchor_percent', new.anchor_percent,
    'anchor_label', new.anchor_label,
    'snippet', app.comment_snippet(new.body)
  );

  for v_member in
    select m.user_id from public.club_memberships m
    where m.club_id = new.club_id and m.user_id is distinct from new.author_id
  loop
    -- Never tell anyone about a comment they can't read yet.
    continue when new.anchor_percent > app.position_of(v_member.user_id, new.book_id);
    if v_member.user_id = v_parent_author then
      perform app.notify(v_member.user_id, 'reply', new.author_id, new.club_id, new.id, v_data);
    else
      perform app.notify(
        v_member.user_id, 'discussion', new.author_id, new.club_id, new.id, v_data,
        'discussion:' || new.club_book_id
      );
    end if;
  end loop;
  return null;
end;
$$;

create trigger comments_notify after insert on public.comments
  for each row execute function app.notify_comment();

-- A deleted or hidden comment takes its words out of notifications. A notification about
-- that comment alone goes away.
create function app.notify_comment_removed()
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
  elsif new.body is distinct from old.body and new.deleted_at is null then
    -- Edited: keep the snippet current (the anchor can only move later, and the notification
    -- stays with the people who could read it before).
    update public.notifications set data = data || jsonb_build_object('snippet', app.comment_snippet(new.body))
    where data ->> 'comment_id' = new.id::text;
  end if;
  return null;
end;
$$;

create trigger comments_notify_removed after update on public.comments
  for each row execute function app.notify_comment_removed();

-- ---------------------------------------------------------------------------
-- Meetings
-- ---------------------------------------------------------------------------

alter table public.meetings add column reminded_at timestamptz;

create function app.meeting_data(p_meeting public.meetings)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'club_name', (select name from public.clubs where id = p_meeting.club_id),
    'meeting_id', p_meeting.id,
    'title', p_meeting.title,
    'starts_at', p_meeting.starts_at,
    'timezone', p_meeting.timezone,
    'location', p_meeting.location
  );
$$;

create function app.notify_meetings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member record;
  v_kind text;
  v_row public.meetings;
begin
  if tg_op = 'INSERT' then
    v_kind := 'meeting_new';
    v_row := new;
  elsif tg_op = 'UPDATE' then
    if (new.starts_at, new.location, new.video_url) is not distinct from (old.starts_at, old.location, old.video_url) then
      return null;
    end if;
    v_kind := 'meeting_changed';
    v_row := new;
    -- A moved meeting gets a fresh reminder.
    if new.starts_at is distinct from old.starts_at then
      update public.meetings set reminded_at = null where id = new.id and reminded_at is not null;
    end if;
  else
    -- Past meetings vanish quietly.
    if old.starts_at < now() then
      return null;
    end if;
    v_kind := 'meeting_cancelled';
    v_row := old;
    -- Earlier notifications about it would lead nowhere.
    delete from public.notifications where subject_id = old.id and kind <> 'meeting_cancelled' and read_at is null;
  end if;

  for v_member in select m.user_id from public.club_memberships m where m.club_id = v_row.club_id loop
    perform app.notify(
      v_member.user_id, v_kind, coalesce(auth.uid(), v_row.created_by), v_row.club_id,
      case when v_kind = 'meeting_cancelled' then null else v_row.id end,
      app.meeting_data(v_row)
    );
  end loop;
  return null;
end;
$$;

create trigger meetings_notify after insert or delete on public.meetings
  for each row execute function app.notify_meetings();
create trigger meetings_notify_update after update of starts_at, location, video_url on public.meetings
  for each row execute function app.notify_meetings();

-- Reminders for meetings in the next day, once each. Run by pg_cron (hourly) and by the
-- website's daily cron. People who said they can't come aren't reminded.
create function public.queue_meeting_reminders()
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

revoke execute on function public.queue_meeting_reminders() from public, anon, authenticated;
grant execute on function public.queue_meeting_reminders() to service_role;

-- ---------------------------------------------------------------------------
-- Club activity: rounds, polls, new club reads, new members
-- ---------------------------------------------------------------------------

create function app.notify_club_members(
  p_club uuid, p_kind text, p_actor uuid, p_subject uuid, p_data jsonb, p_group text default null,
  p_admins_only boolean default false
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member record;
  v_data jsonb := coalesce(p_data, '{}'::jsonb) || jsonb_build_object('club_name', (select name from public.clubs where id = p_club));
begin
  for v_member in
    select m.user_id from public.club_memberships m
    where m.club_id = p_club and (not p_admins_only or m.role in ('owner', 'admin'))
  loop
    perform app.notify(v_member.user_id, p_kind, p_actor, p_club, p_subject, v_data, p_group);
  end loop;
end;
$$;

revoke execute on function app.notify_club_members(uuid, text, uuid, uuid, jsonb, text, boolean) from public, anon, authenticated;

create function app.notify_rounds()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' and new.status = 'nominating' then
    perform app.notify_club_members(new.club_id, 'round_nominating', coalesce(auth.uid(), new.created_by), new.id,
      jsonb_build_object('round_title', new.title, 'nominations_per_member', new.nominations_per_member));
  elsif tg_op = 'UPDATE' and old.status = 'nominating' and new.status = 'voting' then
    perform app.notify_club_members(new.club_id, 'round_voting', auth.uid(), new.id,
      jsonb_build_object('round_title', new.title));
  end if;
  return null;
end;
$$;

create trigger book_rounds_notify after insert or update of status on public.book_rounds
  for each row execute function app.notify_rounds();

create function app.notify_polls()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform app.notify_club_members(new.club_id, 'poll', coalesce(auth.uid(), new.created_by), new.id,
    jsonb_build_object('question', new.question));
  return null;
end;
$$;

create trigger polls_notify after insert on public.polls
  for each row execute function app.notify_polls();

create function app.notify_club_books()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform app.notify_club_members(new.club_id, 'club_read', coalesce(auth.uid(), new.added_by), new.id,
    jsonb_build_object(
      'book_title', (select title from public.books where id = new.book_id),
      'book_id', new.book_id,
      'club_book_id', new.id,
      'status', new.status,
      -- Picked by a vote that just closed?
      'from_vote', exists (
        select 1 from public.book_rounds r
        where r.club_id = new.club_id and r.winner_book_id = new.book_id and r.closed_at > now() - interval '1 minute'
      )
    ));
  return null;
end;
$$;

create trigger club_books_notify after insert on public.club_books
  for each row execute function app.notify_club_books();

create function app.notify_memberships()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.role <> 'owner' then
    perform app.notify_club_members(new.club_id, 'member_joined', new.user_id, new.user_id,
      jsonb_build_object('username', (select username from public.profiles where id = new.user_id)),
      'joined:' || new.club_id, true);
  end if;
  return null;
end;
$$;

create trigger club_memberships_notify after insert on public.club_memberships
  for each row execute function app.notify_memberships();

-- ---------------------------------------------------------------------------
-- Cheers
-- ---------------------------------------------------------------------------

-- progress_events ids are bigints, so cheers keep theirs in data rather than subject_id.
create function app.notify_cheers()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform app.notify(
    new.to_user, 'cheer', new.from_user, null, null,
    jsonb_build_object(
      'emoji', new.emoji,
      'progress_event_id', new.progress_event_id,
      'book_id', (select e.book_id from public.progress_events e where e.id = new.progress_event_id),
      'book_title', (
        select b.title from public.progress_events e join public.books b on b.id = e.book_id
        where e.id = new.progress_event_id
      )
    ),
    'cheer'
  );
  return null;
end;
$$;

create trigger cheers_notify after insert on public.cheers
  for each row execute function app.notify_cheers();

-- ---------------------------------------------------------------------------
-- Reading the list: mark read, badge counts
-- ---------------------------------------------------------------------------

-- Mark some (or, with null, all) of your notifications read. Returns how many are still unread.
create function public.mark_notifications_read(p_ids uuid[] default null)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_left int;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  update public.notifications set read_at = now()
  where user_id = auth.uid() and read_at is null and (p_ids is null or id = any (p_ids));
  select count(*) into v_left from public.notifications where user_id = auth.uid() and read_at is null;
  return v_left;
end;
$$;

-- Mark read everything about one place you just looked at: a discussion, a club, your friend list.
create function public.mark_notifications_read_for(p_club uuid default null, p_club_book uuid default null, p_friends boolean default false)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_left int;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  update public.notifications set read_at = now()
  where user_id = auth.uid() and read_at is null
    and (
      (p_club_book is not null and data ->> 'club_book_id' = p_club_book::text and kind in ('reply', 'discussion'))
      or (p_club is not null and p_club_book is null and club_id = p_club and kind not in ('reply', 'discussion'))
      or (p_friends and kind in ('friend_request', 'friend_accepted'))
    );
  select count(*) into v_left from public.notifications where user_id = auth.uid() and read_at is null;
  return v_left;
end;
$$;

-- Unread counts for the bell and the tab badges.
create function public.notification_badges()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'unread', count(*),
    'friends', count(*) filter (where kind in ('friend_request', 'friend_accepted')),
    'clubs', coalesce(
      (
        select jsonb_object_agg(club_id, n)
        from (
          select club_id, count(*) as n from public.notifications
          where user_id = auth.uid() and read_at is null and club_id is not null
          group by club_id
        ) per_club
      ),
      '{}'::jsonb
    )
  )
  from public.notifications
  where user_id = auth.uid() and read_at is null;
$$;

revoke execute on function public.mark_notifications_read(uuid[]) from public, anon;
grant execute on function public.mark_notifications_read(uuid[]) to authenticated;
revoke execute on function public.mark_notifications_read_for(uuid, uuid, boolean) from public, anon;
grant execute on function public.mark_notifications_read_for(uuid, uuid, boolean) to authenticated;
revoke execute on function public.notification_badges() from public, anon;
grant execute on function public.notification_badges() to authenticated;

alter table public.notifications enable row level security;

create policy notifications_select_own on public.notifications for select to authenticated
  using (user_id = auth.uid());
create policy notifications_update_own on public.notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy notifications_delete_own on public.notifications for delete to authenticated
  using (user_id = auth.uid());

grant select, delete on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;
grant all on public.notifications to service_role;

-- ---------------------------------------------------------------------------
-- Push devices (iPhone)
-- ---------------------------------------------------------------------------

create table public.push_devices (
  -- APNs device token (hex).
  token text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  platform text not null default 'ios',
  -- Debug builds get sandbox tokens; TestFlight and App Store builds production ones.
  environment text not null default 'production',
  app_version text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint push_devices_token_format check (token ~ '^[0-9a-f]{32,200}$'),
  constraint push_devices_platform check (platform in ('ios')),
  constraint push_devices_environment check (environment in ('sandbox', 'production')),
  constraint push_devices_app_version_length check (app_version is null or char_length(app_version) <= 40)
);

create index push_devices_user_idx on public.push_devices (user_id);

alter table public.push_devices enable row level security;

create policy push_devices_select_own on public.push_devices for select to authenticated
  using (user_id = auth.uid());
create policy push_devices_delete_own on public.push_devices for delete to authenticated
  using (user_id = auth.uid());

grant select, delete on public.push_devices to authenticated;
grant all on public.push_devices to service_role;

-- A phone's token moves with whoever is signed in on it.
create function public.register_push_device(p_token text, p_environment text default 'production', p_app_version text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  insert into public.push_devices (token, user_id, environment, app_version)
  values (lower(p_token), auth.uid(), p_environment, p_app_version)
  on conflict (token) do update set
    user_id = excluded.user_id,
    environment = excluded.environment,
    app_version = excluded.app_version,
    updated_at = now();
end;
$$;

create function public.unregister_push_device(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.push_devices where token = lower(p_token) and user_id = auth.uid();
$$;

revoke execute on function public.register_push_device(text, text, text) from public, anon;
grant execute on function public.register_push_device(text, text, text) to authenticated;
revoke execute on function public.unregister_push_device(text) from public, anon;
grant execute on function public.unregister_push_device(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Delivery (service role only)
-- ---------------------------------------------------------------------------

/**
 * Claim notifications that haven't been pushed or emailed yet, with what the sender needs
 * about each recipient. Rows older than two days are marked handled without sending.
 */
create function public.claim_notification_deliveries(p_limit int default 200)
returns table (
  notification jsonb,
  email text,
  settings jsonb,
  filter_profanity boolean,
  unread int,
  devices jsonb
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.notifications set delivered_at = now()
  where delivered_at is null and created_at < now() - interval '2 days';

  return query
  with claimed as (
    update public.notifications n set delivered_at = now()
    where n.id in (
      select id from public.notifications
      where delivered_at is null
      order by created_at
      limit greatest(1, least(p_limit, 500))
      for update skip locked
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
    )
  from claimed c
  join auth.users u on u.id = c.user_id
  left join public.profiles p on p.id = c.user_id
  left join public.user_settings s on s.user_id = c.user_id;
end;
$$;

revoke execute on function public.claim_notification_deliveries(int) from public, anon, authenticated;
grant execute on function public.claim_notification_deliveries(int) to service_role;

-- Old read notifications are cleared out by the sweep.
create function public.prune_notifications()
returns int
language sql
security definer
set search_path = ''
as $$
  with gone as (
    delete from public.notifications
    where (read_at is not null and read_at < now() - interval '60 days')
       or updated_at < now() - interval '180 days'
    returning 1
  )
  select count(*)::int from gone;
$$;

revoke execute on function public.prune_notifications() from public, anon, authenticated;
grant execute on function public.prune_notifications() to service_role;

-- Wake the sender as soon as notifications are written (pg_net sends after commit).
-- Without pg_net (tests, local Postgres) this does nothing and the cron sweep delivers.
create table app.config (
  key text primary key,
  value text not null
);

insert into app.config (key, value)
values ('deliver_url', 'https://bookworms.live/api/v1/notifications/deliver');

create function app.wake_notification_delivery()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text := (select value from app.config where key = 'deliver_url');
begin
  if v_url is not null and to_regprocedure('net.http_post(text, jsonb, jsonb, jsonb, integer)') is not null then
    execute 'select net.http_post(url := $1, body := $2, timeout_milliseconds := 10000)'
      using v_url, '{"source":"db"}'::jsonb;
  end if;
  return null;
exception when others then
  -- Delivery is best effort; never fail the write that caused it.
  return null;
end;
$$;

create trigger notifications_wake after insert on public.notifications
  for each statement execute function app.wake_notification_delivery();

-- pg_net (wake-ups) and pg_cron (hourly meeting reminders) on hosted Supabase. Plain Postgres
-- doesn't have them; that's fine.
do $$
begin
  create extension if not exists pg_net with schema extensions;
exception when others then
  raise notice 'pg_net not available: %', sqlerrm;
end
$$;

do $$
begin
  create extension if not exists pg_cron;
  perform cron.schedule('aurora-meeting-reminders', '7 * * * *', 'select public.queue_meeting_reminders()');
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
