-- When a friend was last active, for the caption under their name on Friends.
--
-- The caption used to be the time of their last progress log, so a friend who opened the app
-- and cheered you today still read "22h ago". Now any time someone has the app or the website
-- open counts: notification_badges() runs on every app launch and return to the foreground and
-- every minute while a website tab is visible, so it stamps the caller as active. Doing things
-- that can happen without the app open (a widget log, an Audible screenshot share) or that are
-- clearly activity (cheers, comments, quotes, notes, votes) stamps it too.
--
-- Only the time is kept, at most once a minute. Friends see it under the same rules as
-- "reading now": they can see your shelf and you left "Show when I'm reading" on.

create table public.user_last_active (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  active_at timestamptz not null default now()
);

alter table public.user_last_active enable row level security;

create policy user_last_active_select on public.user_last_active for select to authenticated
  using (
    user_id = (select auth.uid())
    or (app.can_see_reader(user_id) and app.shows_reading_now(user_id))
  );

-- Written only by app.touch_last_active(), so nobody can set someone else's (or a fake) time.
grant select on public.user_last_active to authenticated;
grant all on public.user_last_active to service_role;

-- Stamps the signed-in caller as active now. Cheap: writes at most once a minute, and does
-- nothing for the website's server or background jobs (no signed-in user) or for someone who
-- has no profile yet.
create function app.touch_last_active()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    return;
  end if;
  insert into public.user_last_active (user_id, active_at)
  select v_user, now()
  where exists (select 1 from public.profiles where id = v_user)
  on conflict (user_id) do update
    set active_at = excluded.active_at
    where public.user_last_active.active_at < now() - interval '1 minute';
end;
$$;

revoke execute on function app.touch_last_active() from public, anon;

create function app.touch_last_active_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform app.touch_last_active();
  return null;
end;
$$;

-- One stamp per statement, whatever the table.
create trigger progress_events_last_active after insert on public.progress_events
  for each statement execute function app.touch_last_active_trigger();
create trigger cheers_last_active after insert on public.cheers
  for each statement execute function app.touch_last_active_trigger();
create trigger comments_last_active after insert on public.comments
  for each statement execute function app.touch_last_active_trigger();
create trigger comment_reactions_last_active after insert on public.comment_reactions
  for each statement execute function app.touch_last_active_trigger();
create trigger quotes_last_active after insert on public.quotes
  for each statement execute function app.touch_last_active_trigger();
create trigger friend_notes_last_active after insert on public.friend_notes
  for each statement execute function app.touch_last_active_trigger();
create trigger guestbook_entries_last_active after insert on public.guestbook_entries
  for each statement execute function app.touch_last_active_trigger();
create trigger poll_votes_last_active after insert on public.poll_votes
  for each statement execute function app.touch_last_active_trigger();
create trigger meeting_rsvps_last_active after insert or update on public.meeting_rsvps
  for each statement execute function app.touch_last_active_trigger();
create trigger reading_presence_last_active after insert or update on public.reading_presence
  for each statement execute function app.touch_last_active_trigger();

-- The badge counts every app and website asks for while open; now also "I'm here".
-- (Was a stable SQL function; volatile so it may write. The apps call it with POST.)
create or replace function public.notification_badges()
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform app.touch_last_active();
  return (
    select jsonb_build_object(
      'unread', count(*),
      'friends', count(*) filter (where kind in ('friend_request', 'friend_accepted', 'duel_challenge', 'duel_accepted', 'duel_result')),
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
    where user_id = auth.uid() and read_at is null
  );
end;
$$;
