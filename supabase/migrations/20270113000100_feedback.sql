-- In-app feedback: "Send feedback" on the website and the iPhone app.
--
-- A reader writes a note (what's confusing, what's broken, what they'd like). It goes to the
-- people who run Book Worms (app.operators): a push notification, and a Feedback list in the
-- operator inbox at /reports. Readers can't read anyone's feedback, not even their own list:
-- it's a one-way note, like an email to support.
--
-- TestFlight feedback (screenshots with a comment, sent from the beta app) is copied in by
-- scripts/testflight-feedback.mjs (a scheduled GitHub Action) with source 'testflight', so
-- everything readers tell us is in one list.

create table public.feedback (
  id uuid primary key default gen_random_uuid(),
  user_id uuid default auth.uid() references auth.users (id) on delete set null,
  body text not null check (char_length(btrim(body)) between 1 and 2000),
  platform text not null check (platform in ('web', 'ios')),
  -- Where they were and what they ran, so a bug can be found again. All optional.
  screen text check (screen is null or char_length(screen) <= 200),
  app_version text check (app_version is null or char_length(app_version) <= 40),
  device text check (device is null or char_length(device) <= 120),
  source text not null default 'app' check (source in ('app', 'testflight')),
  -- The TestFlight submission id, so a copy runs again without duplicates.
  external_id text unique,
  created_at timestamptz not null default now(),
  handled_at timestamptz
);

create index feedback_created on public.feedback (created_at desc);

alter table public.feedback enable row level security;

-- Anyone signed in may send feedback as themselves. Nobody selects, updates or deletes
-- through the API: operators read it with public.operator_feedback().
create policy feedback_insert on public.feedback
  for insert to authenticated
  with check (user_id = (select auth.uid()) and handled_at is null and source = 'app' and external_id is null);

revoke all on public.feedback from public, anon, authenticated;
grant insert (body, platform, screen, app_version, device) on public.feedback to authenticated;
grant all on public.feedback to service_role;

-- ---------------------------------------------------------------------------
-- Tell operators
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
  'feedback'
));

create function app.notify_feedback()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_operator uuid;
begin
  -- A problem telling operators must never stop the feedback itself from being saved.
  begin
    for v_operator in select user_id from app.operators loop
      -- Unread feedback folds into one notification ("3 new notes").
      perform app.notify(
        v_operator, 'feedback', null, null, new.id,
        jsonb_build_object('platform', new.platform, 'source', new.source, 'snippet', left(new.body, 140)),
        'feedback'
      );
    end loop;
  exception when others then
    raise warning 'feedback notification failed: %', sqlerrm;
  end;
  return new;
end;
$$;

create trigger feedback_notify after insert on public.feedback
  for each row execute function app.notify_feedback();

-- ---------------------------------------------------------------------------
-- The inbox
-- ---------------------------------------------------------------------------

/** Every note, newest first, unhandled ones first. Operators only; anyone else gets an error. */
create function public.operator_feedback(p_limit int default 200)
returns table (
  id uuid,
  body text,
  platform text,
  screen text,
  app_version text,
  device text,
  source text,
  created_at timestamptz,
  handled_at timestamptz,
  sender_name text,
  sender_username text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not app.is_operator() then
    raise exception 'operators only' using errcode = '42501';
  end if;
  return query
    select f.id, f.body, f.platform, f.screen, f.app_version, f.device, f.source, f.created_at, f.handled_at,
           p.display_name, p.username
    from public.feedback f
    left join public.profiles p on p.id = f.user_id
    order by (f.handled_at is null) desc, f.created_at desc
    limit greatest(1, least(coalesce(p_limit, 200), 500));
end;
$$;

revoke execute on function public.operator_feedback(int) from public, anon;
grant execute on function public.operator_feedback(int) to authenticated;

/** Mark a note handled (or open again). Operators only. */
create function public.operator_mark_feedback(p_feedback uuid, p_handled boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not app.is_operator() then
    raise exception 'operators only' using errcode = '42501';
  end if;
  update public.feedback
  set handled_at = case when p_handled then now() else null end
  where id = p_feedback;
end;
$$;

revoke execute on function public.operator_mark_feedback(uuid, boolean) from public, anon;
grant execute on function public.operator_mark_feedback(uuid, boolean) to authenticated;
