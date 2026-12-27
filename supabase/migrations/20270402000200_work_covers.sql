-- Suggestions wear the cover a book gets once it is added.
--
-- Discover, "More like this" and "More by" showed whichever cover Open Library lists first for
-- a work: a blank binding, a library copy, a German edition. The check that picks a cover
-- people know (src/lib/covers.ts) ran only for books on somebody's shelf, so a suggestion
-- changed its cover shortly after it was added.
--
-- 1. work_covers keeps the check's answer for works nobody has added yet, for each language.
--    A suggestion shows it, and the check of a newly added book uses the same answer. A row
--    without checked_at is waiting to be looked up.
-- 2. cover_catch_up_batch also hands out books that have a cover nobody checked: one opened
--    from a suggestion has a row here, but is on no shelf.
-- 3. The job that does both runs every ten minutes instead of hourly, so a suggestion doesn't
--    wait for hours. A run with nothing due ends at once.

-- 1 ---------------------------------------------------------------------------------------

-- Public catalog facts only, nothing about who was shown what. The server's alone, like
-- book_search_cache: no policies, so signed-in clients can neither read nor change it.
create table public.work_covers (
  open_library_id text not null check (open_library_id ~ '^OL[0-9]{1,12}W$'),
  -- The reader's language as Open Library writes it ("eng").
  lang text not null default 'eng' check (lang ~ '^[a-z]{3}$'),
  -- The title it was suggested under, to judge its editions by if the work has none.
  title text not null check (char_length(title) between 1 and 500),
  -- Null once checked: no edition's cover is safe to pick.
  cover_url text check (app.is_catalog_cover(cover_url)),
  -- The work's own title, and the one in this language when that differs.
  work_title text check (char_length(work_title) <= 500),
  local_title text check (char_length(local_title) between 1 and 500),
  wanted_at timestamptz not null default now(),
  checked_at timestamptz,
  primary key (open_library_id, lang)
);

alter table public.work_covers enable row level security;
revoke all on table public.work_covers from anon, authenticated;
grant all on table public.work_covers to service_role;

create index work_covers_wanted_idx on public.work_covers (wanted_at) where checked_at is null;

-- 2 ---------------------------------------------------------------------------------------

create or replace function public.cover_catch_up_batch(p_limit int default 20)
returns table (id uuid, title text, authors text[], isbn13 text, open_library_id text, cover_url text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.title, b.authors, b.isbn13, b.open_library_id, b.cover_url
  from public.books b
  where b.merged_into is null
    and b.comic_kind is distinct from 'issue'
    and case
      when b.cover_url is null then
        b.cover_checked_at is null
        or b.cover_checked_at < now() - case
          when b.created_at > now() - interval '30 days' then interval '20 hours'
          else interval '7 days'
        end
      -- Its reader's own visit checks a book on a shelf, in their language, within the hour.
      else b.cover_checked_at is null and b.created_at < now() - interval '1 hour'
    end
  order by exists (select 1 from public.user_books ub where ub.book_id = b.id) desc,
    b.cover_checked_at nulls first, b.created_at
  limit least(greatest(coalesce(p_limit, 20), 1), 100);
$$;

revoke execute on function public.cover_catch_up_batch(int) from public, anon, authenticated;
grant execute on function public.cover_catch_up_batch(int) to service_role;

-- 3 ---------------------------------------------------------------------------------------

-- The same name replaces the hourly schedule.
do $$
begin
  perform cron.schedule(
    'aurora-cover-catch-up',
    '3-59/10 * * * *',
    $job$select app.call_site_job('cover_catch_up_url', '{"source":"db"}'::jsonb, 60000)$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
