-- Books without a cover get another look.
--
-- The cover check asked Open Library only, and marked the book as checked whether or not it
-- found anything. Nothing ever cleared that mark, so a new or small-press book Open Library
-- had no picture of ("Behind the Mirror") stayed without a cover for good.
--
-- Now the website also asks Hardcover and Google Books, and:
-- 1. refresh_book_cover takes a cover from any catalog we use, not just Open Library (the
--    same list books_clean_catalog_fields keeps). Still the server's alone.
-- 2. cover_catch_up_batch hands out books that still have no cover: daily in a book's first
--    month here (covers of new books show up late), weekly after that.
-- 3. pg_cron wakes the website once an hour to look those up.

-- 1 ---------------------------------------------------------------------------------------

create or replace function public.refresh_book_cover(
  p_book uuid,
  p_cover_url text default null,
  p_open_library_id text default null,
  p_title text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old text;
  v_checked timestamptz;
begin
  if p_cover_url is not null and not app.is_catalog_cover(p_cover_url) then
    raise exception 'covers must come from a book catalog we use' using errcode = '22023';
  end if;
  if p_open_library_id is not null and p_open_library_id !~ '^OL[0-9]{1,12}W$' then
    raise exception 'bad Open Library id' using errcode = '22023';
  end if;
  if p_title is not null and char_length(trim(p_title)) not between 1 and 500 then
    raise exception 'bad title' using errcode = '22023';
  end if;

  select cover_url, cover_checked_at into v_old, v_checked from public.books where id = p_book for update;

  update public.books b
  set cover_url = coalesce(p_cover_url, b.cover_url),
      title = case when v_checked is null and p_title is not null then trim(p_title) else b.title end,
      cover_checked_at = now(),
      open_library_id = coalesce(
        b.open_library_id,
        case when not exists (select 1 from public.books x where x.open_library_id = p_open_library_id) then p_open_library_id end
      )
  where b.id = p_book;
  return p_cover_url is not null and p_cover_url is distinct from v_old;
end;
$$;

revoke execute on function public.refresh_book_cover(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.refresh_book_cover(uuid, text, text, text) to service_role;

-- 2 ---------------------------------------------------------------------------------------

-- Books on someone's shelf first. Single comic issues get their covers from Metron, and a
-- joined entry shows the book it was joined to.
create function public.cover_catch_up_batch(p_limit int default 20)
returns table (id uuid, title text, authors text[], isbn13 text, open_library_id text, cover_url text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.title, b.authors, b.isbn13, b.open_library_id, b.cover_url
  from public.books b
  where b.cover_url is null
    and b.merged_into is null
    and b.comic_kind is distinct from 'issue'
    and (
      b.cover_checked_at is null
      or b.cover_checked_at < now() - case
        when b.created_at > now() - interval '30 days' then interval '20 hours'
        else interval '7 days'
      end
    )
  order by exists (select 1 from public.user_books ub where ub.book_id = b.id) desc,
    b.cover_checked_at nulls first, b.created_at
  limit least(greatest(coalesce(p_limit, 20), 1), 100);
$$;

revoke execute on function public.cover_catch_up_batch(int) from public, anon, authenticated;
grant execute on function public.cover_catch_up_batch(int) to service_role;

-- 3 ---------------------------------------------------------------------------------------

insert into app.config (key, value)
values ('cover_catch_up_url', 'https://bookworms.live/api/v1/books/covers/catch-up')
on conflict (key) do nothing;

do $$
begin
  perform cron.schedule(
    'aurora-cover-catch-up',
    '53 * * * *',
    $job$select app.call_site_job('cover_catch_up_url', '{"source":"db"}'::jsonb, 60000)$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
