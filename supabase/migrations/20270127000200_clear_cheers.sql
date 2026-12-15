-- Clearing the cheers line on Home (web + iPhone).
--
-- Home lists the last 14 days of cheers you got, and nothing let you put them away, so a cheer sat
-- there for two weeks. Now each reader keeps a "cleared up to" time: Home shows only cheers given
-- after it. Two ways set it, so one clear works everywhere:
--   * the ✕ by the cheers line (public.clear_my_cheers()), which also marks your cheer
--     notifications read, so "New for you" and the badges clear with it;
--   * marking a cheer notification read in "New for you" or the notification list (trigger below).

alter table public.user_settings add column cheers_cleared_at timestamptz;

-- Moves the line forward, never back.
create function app.clear_cheers_up_to(p_user uuid, p_at timestamptz)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.user_settings (user_id, cheers_cleared_at)
  values (p_user, p_at)
  on conflict (user_id) do update
    set cheers_cleared_at = greatest(coalesce(public.user_settings.cheers_cleared_at, '-infinity'::timestamptz), excluded.cheers_cleared_at);
$$;

revoke execute on function app.clear_cheers_up_to(uuid, timestamptz) from public, anon, authenticated;

create function public.clear_my_cheers()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  perform app.clear_cheers_up_to(auth.uid(), now());
  update public.notifications set read_at = now()
  where user_id = auth.uid() and read_at is null and kind = 'cheer';
end;
$$;

revoke execute on function public.clear_my_cheers() from public, anon;
grant execute on function public.clear_my_cheers() to authenticated;

-- A cheer notification folds every cheer since the last one you read, so reading it covers them all.
create function app.cheer_notification_read()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform app.clear_cheers_up_to(new.user_id, new.read_at);
  return null;
end;
$$;

create trigger notifications_cheer_read after update of read_at on public.notifications
  for each row
  when (old.read_at is null and new.read_at is not null and new.kind = 'cheer')
  execute function app.cheer_notification_read();

-- Anyone who already read their cheer notifications gets those cheers off Home now. A cheer that
-- came after a read lands in a new unread notification, so everything before the latest read time
-- has been seen.
insert into public.user_settings (user_id, cheers_cleared_at)
select n.user_id, max(n.read_at)
from public.notifications n
where n.kind = 'cheer' and n.read_at is not null
group by n.user_id
on conflict (user_id) do update
  set cheers_cleared_at = greatest(coalesce(public.user_settings.cheers_cleared_at, '-infinity'::timestamptz), excluded.cheers_cleared_at);
