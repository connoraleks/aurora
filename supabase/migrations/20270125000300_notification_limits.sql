-- Security scan 2026-12-15 (findings F3, F4, F10, F21, F32, F43, F44).
--
-- F3 F10 F32 F43  Friend requests, club invites, duel challenges and guestbook notes could
--                 be undone and sent again without end, each one a new push and email.
--                 Now each person gets at most 3 of each kind from the same person a day.
-- F4 F21          A meeting's time must be a real date (not "infinity") within a sane range,
--                 and its time zone one the database knows. A bad one crashed pages and the
--                 notification sender. (The website also copes with one now.)
-- F44             At most 10 push devices per account: one account registering thousands
--                 of fake tokens slowed every delivery run.

-- F3 F10 F32 F43 ----------------------------------------------------------------------------

create table app.notify_log (
  user_id uuid not null,
  actor_id uuid not null,
  kind text not null,
  at timestamptz not null default now()
);
create index notify_log_pair_idx on app.notify_log (user_id, actor_id, kind, at);
revoke all on app.notify_log from public, anon, authenticated;

create or replace function app.notify(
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
  -- Things one person can undo and send again (a friend request, a club invite, a duel, a
  -- guestbook note) notify the same person at most 3 times a day each. Counted in a log
  -- that undoing doesn't erase.
  if p_actor is not null and p_kind in ('friend_request', 'club_invite', 'duel_challenge', 'guestbook') then
    delete from app.notify_log
    where user_id = p_user and actor_id = p_actor and kind = p_kind and at < now() - interval '1 day';
    if (select count(*) from app.notify_log where user_id = p_user and actor_id = p_actor and kind = p_kind) >= 3 then
      return;
    end if;
    insert into app.notify_log (user_id, actor_id, kind) values (p_user, p_actor, p_kind);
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

-- F4 F21 ------------------------------------------------------------------------------------

alter table public.meetings
  add constraint meetings_real_times check (
    isfinite(starts_at) and starts_at between '2000-01-01' and '2200-01-01'
    and (ends_at is null or (isfinite(ends_at) and ends_at < '2200-01-01'))
  );

create function app.meetings_check_timezone()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = new.timezone) then
    raise exception 'unknown time zone' using errcode = '22023';
  end if;
  return new;
end;
$$;

create trigger meetings_check_timezone before insert or update of timezone on public.meetings
  for each row execute function app.meetings_check_timezone();

-- F44 ---------------------------------------------------------------------------------------

create or replace function public.register_push_device(p_token text, p_environment text default 'production', p_app_version text default null)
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
  -- Keep the 10 most recently seen devices.
  delete from public.push_devices
  where user_id = auth.uid()
    and token not in (
      select token from public.push_devices where user_id = auth.uid() order by updated_at desc limit 10
    );
end;
$$;
