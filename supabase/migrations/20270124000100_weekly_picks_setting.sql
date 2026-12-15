-- A personal off switch for "Picked for you" (Settings > Privacy, web and iPhone).
--
-- The weekly picks send a reader's shelf (titles, authors, status, ratings, moods, Discover
-- tastes and turned-down picks) to Anthropic. Until now the only off switch was for
-- everyone at once (PICKS_ENABLED on the server). A reader can now switch it off for
-- themselves:
--
-- * user_settings.weekly_picks (default on, as before).
-- * claim_reader_picks() refuses while it is off, so the server can never win a claim, and
--   without a claim it never calls Claude. The check is first, so nothing is counted.
-- * Switching it off empties the reader's current list straight away, and no list can be
--   saved while it is off (a request already on its way to Claude finishes into nothing).
-- * The row itself stays, with only the time of the last try, so flipping the switch off
--   and on can't buy more than the usual one try a day.

alter table public.user_settings
  add column weekly_picks boolean not null default true;

comment on column public.user_settings.weekly_picks is
  'Settings > Privacy. False = no "Picked for you": nothing from this reader''s shelf is sent to Anthropic and no list is kept.';

create or replace function public.claim_reader_picks(p_user uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.reader_picks;
begin
  -- Switched off by the reader: never.
  if exists (select 1 from public.user_settings s where s.user_id = p_user and not s.weekly_picks) then
    return false;
  end if;

  insert into public.reader_picks (user_id) values (p_user) on conflict (user_id) do nothing;
  select * into r from public.reader_picks where user_id = p_user for update;

  -- One try a day per reader, whether or not it worked.
  if r.tried_at is not null and r.tried_at > now() - interval '1 day' then
    return false;
  end if;
  -- A fresh list weekly, or sooner once they've finished another book.
  if r.made_at is not null and r.made_at > now() - interval '7 days' and not exists (
    select 1 from public.user_books ub
    where ub.user_id = p_user and ub.status = 'finished' and ub.updated_at > r.made_at
  ) then
    return false;
  end if;

  -- Hard caps for everyone together: 400 calls a month, 50 a day.
  perform pg_advisory_xact_lock(hashtext('public.picks_usage'));
  if (select coalesce(sum(calls), 0) from public.picks_usage
      where day >= date_trunc('month', current_date)::date) >= 400 then
    return false;
  end if;
  insert into public.picks_usage as u (day, calls) values (current_date, 1)
    on conflict (day) do update set calls = u.calls + 1 where u.calls < 50;
  if not found then
    return false;
  end if;

  update public.reader_picks set tried_at = now() where user_id = p_user;
  return true;
end;
$$;

revoke execute on function public.claim_reader_picks(uuid) from public, anon, authenticated;
grant execute on function public.claim_reader_picks(uuid) to service_role;

-- No list while the switch is off, whoever writes the row.
create function app.no_picks_while_off()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.user_settings s where s.user_id = new.user_id and not s.weekly_picks) then
    new.picks := '[]'::jsonb;
    new.basis := 0;
    new.made_at := null;
  end if;
  return new;
end;
$$;

create trigger reader_picks_no_list_while_off
  before insert or update on public.reader_picks
  for each row execute function app.no_picks_while_off();

-- Readers can't write reader_picks themselves, so the emptying runs with the owner's rights.
-- The update is emptied by the trigger above (the setting is already off by now).
create function app.clear_picks_when_off()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.reader_picks set made_at = null where user_id = new.user_id;
  return null;
end;
$$;

create trigger user_settings_weekly_picks_off
  after insert or update of weekly_picks on public.user_settings
  for each row when (not new.weekly_picks)
  execute function app.clear_picks_when_off();
