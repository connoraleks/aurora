-- A book you finish joins the stack of its series.
--
-- Two things kept a new book out ("The Butcher's Masquerade" beside a stack of four Dungeon
-- Crawler Carl books):
-- 1. Nobody had looked up its series. The website only asked for books already in a stack
--    that still had its automatic name, so most of the catalog never got one. Now
--    pg_cron wakes the website to look up the series of every book on anyone's shelf.
-- 2. A stack made by hand only ever held the books put in it. Now a finished book joins it
--    by itself when the stack is of the book's series. Done here rather than in the apps, so
--    both follow the same rule and app versions already installed do too.
--
-- A stack is of a series when it is named after it, or when every book in it belongs to it.
-- The join happens once, when the book becomes Read, when its series becomes known, or when
-- the reader sets the series on their copy; a book taken out of a stack afterwards stays out.

-- 1. The rule ---------------------------------------------------------------------------------

-- "The Dark Tower Series" and "Dark Tower" are one series. Same rules as seriesKey() in
-- src/domain/discovery.ts; null when nothing is left to compare.
create function app.series_key(p_name text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select nullif(
    regexp_replace(
      regexp_replace(
        regexp_replace(lower(p_name), '^(the|a|an)\s+', ''),
        '\m(series|saga|trilogy|cycle|chronicles?|sequence|duology|quartet)\M', '', 'g'),
      '[^[:alnum:]]+', '', 'g'),
    '');
$$;

-- The reader's stack of Read books this book belongs in, if any. p_own_series is the reader's
-- own fix for their copy: null follows the catalog, '' says it is in no series.
create function app.series_stack(p_user uuid, p_book uuid, p_own_series text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  with wanted as (
    select app.series_key(coalesce(p_own_series, (select b.series_name from public.books b where b.id = p_book))) as key
  ),
  stacks as (
    select s.id, s.created_at, count(*) as books,
      bool_and(ub.status = 'finished') as all_read,
      coalesce(app.series_key(s.name) = w.key, false) as named_after,
      bool_and(coalesce(app.series_key(coalesce(ub.own_series_name, b.series_name)) = w.key, false)) as all_in_series
    from wanted w
    join public.book_stacks s on s.user_id = p_user
    join public.user_books ub on ub.stack_id = s.id
    join public.books b on b.id = ub.book_id
    where w.key is not null
    group by s.id, w.key
  )
  select id from stacks
  where all_read and (named_after or all_in_series)
  order by all_in_series desc, books desc, created_at
  limit 1;
$$;

revoke execute on function app.series_key(text) from public, anon, authenticated;
revoke execute on function app.series_stack(uuid, uuid, text) from public, anon, authenticated;

-- 2. When a book joins --------------------------------------------------------------------------

-- Named to run after user_books_touch_library_order, which takes a book that changes status
-- out of the stack it was in.
create function app.user_books_join_series_stack()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'finished' and new.stack_id is null
     and (tg_op = 'INSERT'
       or new.status is distinct from old.status
       or new.own_series_name is distinct from old.own_series_name) then
    new.stack_id := app.series_stack(new.user_id, new.book_id, new.own_series_name);
  end if;
  return new;
end;
$$;

create trigger user_books_touch_series_stack before insert or update on public.user_books
  for each row execute function app.user_books_join_series_stack();

-- The catalog learned a book's series: copies already read join their readers' stacks.
create function app.books_series_found()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.user_books ub
  set stack_id = found.stack
  from (
    select x.id, app.series_stack(x.user_id, x.book_id, null) as stack
    from public.user_books x
    where x.book_id = new.id and x.status = 'finished' and x.stack_id is null and x.own_series_name is null
      and exists (select 1 from public.book_stacks s where s.user_id = x.user_id)
  ) found
  where ub.id = found.id and found.stack is not null;
  return null;
end;
$$;

create trigger books_series_found after update of series_name on public.books
  for each row when (new.series_name is not null and new.series_name is distinct from old.series_name)
  execute function app.books_series_found();

revoke execute on function app.user_books_join_series_stack() from public, anon, authenticated;
revoke execute on function app.books_series_found() from public, anon, authenticated;

-- 3. Looking the series up ----------------------------------------------------------------------

-- Books on someone's shelf with no series: never looked up first, read ones ahead of the
-- rest, then again after 30 days. Comics get theirs from Metron.
create function public.series_catch_up_batch(p_limit int default 20)
returns table (id uuid, title text, authors text[], isbn13 text, audible_asin text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.title, b.authors, b.isbn13, b.audible_asin
  from public.books b
  join lateral (
    select bool_or(ub.status = 'finished') as was_read from public.user_books ub where ub.book_id = b.id
  ) shelf on shelf.was_read is not null
  where b.series_name is null
    and b.comic_kind is null
    and b.merged_into is null
    and (b.series_checked_at is null or b.series_checked_at < now() - interval '30 days')
  order by b.series_checked_at nulls first, shelf.was_read desc, b.created_at
  limit least(greatest(coalesce(p_limit, 20), 1), 100);
$$;

revoke execute on function public.series_catch_up_batch(int) from public, anon, authenticated;
grant execute on function public.series_catch_up_batch(int) to service_role;

insert into app.config (key, value)
values ('series_catch_up_url', 'https://bookworms.live/api/v1/books/series/catch-up')
on conflict (key) do nothing;

do $$
begin
  perform cron.schedule(
    'aurora-series-catch-up',
    '3,33 * * * *',
    $job$select app.call_site_job('series_catch_up_url', '{"source":"db"}'::jsonb, 60000)$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
