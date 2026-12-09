-- Email-first sign-in: after the email step, the sign-in screen shows a password box only for
-- accounts that have a password, and emails a code otherwise (new or passwordless accounts).
--
-- Answers only "password" or "code", and "code" for unknown emails too, so it reveals no more
-- than whether an address has a password here (the same trade-off Google and Microsoft make).

create function public.sign_in_method(p_email text)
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
        and coalesce(u.encrypted_password, '') <> ''
        and u.deleted_at is null
    ) then 'password'
    else 'code'
  end;
$$;

revoke all on function public.sign_in_method(text) from public;
grant execute on function public.sign_in_method(text) to anon, authenticated;
