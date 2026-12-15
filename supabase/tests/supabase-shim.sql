-- Minimal stand-in for the parts of Supabase the migrations rely on, so the schema and
-- its RLS policies can be tested against any plain Postgres (CI, or locally without Docker).
-- Mirrors Supabase: roles anon/authenticated/service_role, auth.users, auth.uid().
-- Never applied to a real Supabase project.

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit bypassrls;
  end if;
end
$$;

create schema if not exists auth;
grant usage on schema auth to anon, authenticated, service_role;

create table if not exists auth.users (
  id uuid primary key default gen_random_uuid(),
  email text unique,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  encrypted_password varchar(255),
  -- Set when the person enters their emailed code (or a provider vouches for the address).
  email_confirmed_at timestamptz,
  last_sign_in_at timestamptz,
  deleted_at timestamptz,
  created_at timestamptz not null default now()
);

create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid;
$$;

grant execute on function auth.uid() to anon, authenticated, service_role;

-- Supabase no longer grants table or sequence privileges to the API roles automatically
-- (enforced on every project since 30 October 2026), so neither does the shim: migrations
-- must grant them explicitly, and a table that forgets fails these tests the way it would
-- fail in production.
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
