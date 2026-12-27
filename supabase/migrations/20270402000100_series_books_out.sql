-- A series' number of books counts the ones that are out.
--
-- "Book 6 of 9 in Dungeon Crawler Carl" with eight books out: Hardcover's number for a series
-- takes in announced books, and we saved it once and never asked again. Now the job that looks
-- series up (aurora-series-catch-up, twice an hour) also counts them: each series once a week,
-- so a new book counts soon after it comes out, and at once when the catalog gets a book of it.
-- The number stays in books.series_count, so every screen, the "Series finisher" award and app
-- versions already installed follow it.

-- When each of Hardcover's series was last counted, and what the answer was.
create table app.series_counts (
  hardcover_series_id text primary key,
  books_out int check (books_out between 1 and 10000),
  counted_at timestamptz not null default now()
);
alter table app.series_counts enable row level security;

create function public.series_to_count(p_limit int default 25)
returns table (hardcover_series_id text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.hardcover_series_id
  from public.books b
  left join app.series_counts c on c.hardcover_series_id = b.hardcover_series_id
  where b.hardcover_series_id ~ '^[0-9]{1,9}$'
    and b.comic_kind is null
  group by b.hardcover_series_id, c.counted_at, c.books_out
  having c.counted_at is null
    or c.counted_at < now() - interval '7 days'
    or bool_or(b.series_count is distinct from c.books_out)
  order by c.counted_at nulls first, b.hardcover_series_id
  limit least(greatest(coalesce(p_limit, 25), 1), 100);
$$;

-- p_counts: [{"id": "12717", "known": true, "books_out": 8}]. known is false for a series
-- Hardcover didn't answer about: it keeps its number and waits its week like the others.
create function public.save_series_counts(p_counts jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into app.series_counts as c (hardcover_series_id, books_out, counted_at)
  select x.id,
    case when x.known then case when x.books_out between 1 and 10000 then x.books_out end
      else coalesce(
        (select s.books_out from app.series_counts s where s.hardcover_series_id = x.id),
        (select max(b.series_count) from public.books b where b.hardcover_series_id = x.id)) end,
    now()
  from jsonb_to_recordset(p_counts) as x(id text, known boolean, books_out int)
  on conflict (hardcover_series_id) do update set books_out = excluded.books_out, counted_at = excluded.counted_at;

  update public.books b
  set series_count = c.books_out
  from app.series_counts c
  where c.hardcover_series_id = b.hardcover_series_id
    and c.hardcover_series_id in (select x.id from jsonb_to_recordset(p_counts) as x(id text))
    and b.comic_kind is null
    and b.series_count is distinct from c.books_out;
end;
$$;

revoke execute on function public.series_to_count(int) from public, anon, authenticated;
revoke execute on function public.save_series_counts(jsonb) from public, anon, authenticated;
grant execute on function public.series_to_count(int) to service_role;
grant execute on function public.save_series_counts(jsonb) to service_role;
