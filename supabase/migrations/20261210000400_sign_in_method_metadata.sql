-- Fix: sign_in_method asked every email-code account for a password.
--
-- Supabase stores a random password for accounts created by an email code or magic link, so
-- auth.users.encrypted_password is never empty and can't tell us whether the person chose one.
-- The app records `has_password` in user metadata when someone sets a password, so use that.

create or replace function public.sign_in_method(p_email text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when exists (
      select 1
      from auth.users u
      where lower(u.email) = lower(trim(p_email))
        and u.deleted_at is null
        and u.raw_user_meta_data ->> 'has_password' = 'true'
    ) then 'password'
    else 'code'
  end;
$$;
