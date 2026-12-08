-- Aurora foundation: shared types, private helper schema, and utility triggers.
--
-- Conventions used across every migration:
--   * Every table in `public` has row-level security enabled. Policies target the
--     `authenticated` role only; `anon` can read nothing unless a function says so.
--   * Security-definer helpers live in the `app` schema, which is NOT exposed through
--     the Data API. Functions the clients may call (RPCs) live in `public`.
--   * Security-definer functions pin `search_path = ''` and fully qualify names.
--   * Book FILES are never stored here. Only metadata and reading positions.

create schema if not exists app;
grant usage on schema app to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------

create type public.club_role as enum ('owner', 'admin', 'member');
create type public.reading_format as enum ('physical', 'ebook', 'audiobook');
create type public.shelf_status as enum ('want_to_read', 'reading', 'finished', 'did_not_finish');
create type public.reading_source as enum ('manual', 'in_app', 'goodreads', 'storygraph', 'hardcover');
create type public.friendship_status as enum ('pending', 'accepted');
create type public.club_book_status as enum ('upcoming', 'current', 'finished');
create type public.rsvp_response as enum ('going', 'maybe', 'not_going');
create type public.report_subject as enum ('user', 'comment', 'club', 'meeting');
create type public.report_reason as enum ('spam', 'harassment', 'hate', 'sexual', 'spoilers', 'piracy', 'other');
create type public.report_status as enum ('open', 'actioned', 'dismissed');

-- ---------------------------------------------------------------------------
-- Utilities
-- ---------------------------------------------------------------------------

create function app.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- Human-friendly random code (no 0/O/1/I/L). 31^10 ≈ 8e14 possibilities.
create function app.random_code(len int default 10)
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  bytes bytea := '';
  raw bytea;
  result text := '';
  i int;
begin
  -- gen_random_uuid() is backed by a CSPRNG. Bytes 7 and 9 carry fixed version and
  -- variant bits, so only the fully random bytes 1-6 and 11-16 are used.
  while length(bytes) < len loop
    raw := uuid_send(gen_random_uuid());
    bytes := bytes || substring(raw from 1 for 6) || substring(raw from 11 for 6);
  end loop;
  for i in 0 .. len - 1 loop
    result := result || substr(alphabet, (get_byte(bytes, i) % length(alphabet)) + 1, 1);
  end loop;
  return result;
end;
$$;
