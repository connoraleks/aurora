-- A profile used to be created the moment an email was typed into sign-in: asking for a
-- code makes the auth.users row, and a trigger made the profile from the part of the email
-- before the @. So a typo, or someone else's address, left a profile nobody owned. It held a
-- username (the real person later got "jane_48213"), and any signed-in user who knew that
-- username could open its page.
--
-- Now the hidden sign-in record still appears at once (Supabase needs it to send the code),
-- but the profile is only made once the email is proven: the code is entered, or the account
-- arrives already confirmed (Apple, Google). A first sign-in also makes it, as a safety net,
-- so nobody can ever be signed in without a profile.
--
-- Sign-ups that are never confirmed are deleted after a day.

create or replace function app.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  base text;
  candidate text;
  display text;
begin
  -- Not proven yet: no profile. The update trigger below calls this again when it is.
  if new.email_confirmed_at is null and new.last_sign_in_at is null then
    return new;
  end if;
  if exists (select 1 from public.profiles p where p.id = new.id) then
    return new;
  end if;

  base := lower(coalesce(new.raw_user_meta_data ->> 'username', split_part(coalesce(new.email, ''), '@', 1)));
  base := regexp_replace(base, '[^a-z0-9_]', '', 'g');
  if char_length(base) < 3 then
    base := 'reader';
  end if;
  base := left(base, 18);

  candidate := base;
  while exists (select 1 from public.profiles p where p.username = candidate) loop
    candidate := base || '_' || lpad((floor(random() * 100000))::int::text, 5, '0');
  end loop;

  display := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
    split_part(coalesce(new.email, 'Reader'), '@', 1)
  );

  insert into public.profiles (id, username, display_name)
  values (new.id, candidate, left(display, 60))
  on conflict (id) do nothing;
  return new;
end;
$$;

-- Fires whatever columns the statement names, and only when one of the two goes from empty
-- to set, so ordinary updates to auth.users (every token refresh) skip the function.
create trigger on_auth_user_confirmed
  after update on auth.users
  for each row
  when (
    (old.email_confirmed_at is null and new.email_confirmed_at is not null)
    or (old.last_sign_in_at is null and new.last_sign_in_at is not null)
  )
  execute function app.handle_new_user();

-- Profiles made for sign-ups that were never confirmed and never signed in. Nobody has ever
-- been able to use these accounts, so they hold nothing of anyone's. If the person does enter
-- their code later, the trigger above makes them a fresh profile.
delete from public.profiles p
using auth.users u
where u.id = p.id
  and u.email_confirmed_at is null
  and u.last_sign_in_at is null;

-- Sign-ups nobody confirmed within a day: typos and abandoned attempts. Deleting the record
-- frees the address to start again cleanly; asking for a new code simply makes a new one.
-- Returns how many were removed.
create function app.purge_unconfirmed_signups()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  removed integer;
begin
  delete from auth.users u
  where u.email_confirmed_at is null
    and u.last_sign_in_at is null
    and u.created_at < now() - interval '24 hours';
  get diagnostics removed = row_count;
  return removed;
end;
$$;

revoke all on function app.purge_unconfirmed_signups() from public, anon, authenticated;

-- Daily, on hosted Supabase. Plain Postgres has no pg_cron; that's fine.
do $$
begin
  perform cron.schedule(
    'aurora-purge-unconfirmed-signups',
    '23 9 * * *',
    $job$select app.purge_unconfirmed_signups()$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
