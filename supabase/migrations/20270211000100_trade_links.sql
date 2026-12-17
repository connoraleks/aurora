-- Linking trades added from the Books tab to the single issues they collect.
--
-- PR 305 linked a trade to its issues only when it came in through comic search (Metron
-- lists what a trade reprints). A trade found in the Books tab is an ordinary book with an
-- ISBN, and Metron can't be asked by ISBN. The Grand Comics Database (comics.org) can: the
-- website looks the ISBN up there, reads which issues the trade reprints, and finds those
-- issues on Metron, so the same "Collects World War Hulk #1–5" line and the "you've read
-- these" count work for both kinds of trade.
--
--   * books.gcd_id: the trade's issue id at the Grand Comics Database, for the credit link;
--   * books.collects_checked_at: when the website last asked, found or not, so a book is
--     asked once (again after 90 days when nothing was found: the database grows);
--   * trade_link_due(p_book) / trade_link_batch(p_limit): the books still to ask about;
--   * set_trade_collects(...): saves what was found.
-- Only the website's server calls these (service role). collects_metron_ids may stay empty
-- when Metron doesn't know the issues; the label still says what the trade collects.

alter table public.books
  add column gcd_id text,
  add column collects_checked_at timestamptz,
  add constraint books_gcd_id_format check (gcd_id is null or gcd_id ~ '^[0-9]{1,12}$');

-- Which books are worth asking about: they have an ISBN, aren't single issues, have no
-- collects line yet, and are comics (a comic kind from comic search, or Graphic novels as a
-- genre from the catalogs).
create function app.trade_link_wanted(b public.books)
returns boolean
language sql
stable
set search_path = ''
as $$
  select b.isbn13 is not null
    and b.collects_label is null
    and b.comic_kind is distinct from 'issue'
    and (b.comic_kind is not null or 'graphic-novels' = any (b.subjects))
    and (b.collects_checked_at is null or (b.gcd_id is null and b.collects_checked_at < now() - interval '90 days'));
$$;

-- One book, when it's due (the book page asks this after it has loaded).
create function public.trade_link_due(p_book uuid)
returns table (id uuid, isbn13 text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.isbn13
  from public.books b
  where b.id = p_book and app.trade_link_wanted(b);
$$;

-- The hourly catch-up: books on someone's shelf still to ask about, never asked first.
create function public.trade_link_batch(p_limit int default 20)
returns table (id uuid, isbn13 text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.isbn13
  from public.books b
  where app.trade_link_wanted(b)
    and exists (select 1 from public.user_books ub where ub.book_id = b.id)
  order by b.collects_checked_at nulls first, b.created_at
  limit least(greatest(coalesce(p_limit, 20), 1), 100);
$$;

-- Saves a lookup. No label = nothing found (the book is marked as asked). A label is only
-- written where none is yet, and never on a single issue; Metron ids are kept only when
-- they look like Metron ids.
create function public.set_trade_collects(p_book uuid, p_gcd_id text, p_metron_ids text[], p_label text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids text[];
  v_label text := nullif(left(trim(coalesce(p_label, '')), 300), '');
  v_gcd text := case when p_gcd_id ~ '^[0-9]{1,12}$' then p_gcd_id end;
begin
  select array_agg(x order by ord) into v_ids
  from (
    select distinct on (x) x, ord
    from unnest(coalesce(p_metron_ids, '{}')) with ordinality as t(x, ord)
    where x ~ '^[0-9]{1,12}$'
    order by x, ord
  ) s;
  update public.books b
  set gcd_id = coalesce(v_gcd, b.gcd_id),
      collects_checked_at = now(),
      collects_label = case when b.collects_label is null and v_label is not null then v_label else b.collects_label end,
      collects_metron_ids = case
        when b.collects_label is null and v_label is not null and coalesce(cardinality(v_ids), 0) > 0 then v_ids[1:300]
        else b.collects_metron_ids
      end
  where b.id = p_book
    and b.comic_kind is distinct from 'issue';
  return found;
end;
$$;

revoke execute on function app.trade_link_wanted(public.books) from public, anon, authenticated;
revoke execute on function public.trade_link_due(uuid) from public, anon, authenticated;
revoke execute on function public.trade_link_batch(int) from public, anon, authenticated;
revoke execute on function public.set_trade_collects(uuid, text, text[], text) from public, anon, authenticated;
grant execute on function public.trade_link_due(uuid) to service_role;
grant execute on function public.trade_link_batch(int) to service_role;
grant execute on function public.set_trade_collects(uuid, text, text[], text) to service_role;

-- The hourly job's address, woken by pg_cron like the genre catch-up.
insert into app.config (key, value)
values ('trade_link_url', 'https://bookworms.live/api/v1/comics/trades/catch-up')
on conflict (key) do nothing;

do $$
begin
  perform cron.schedule(
    'aurora-trade-links',
    '23 * * * *',
    $job$select app.call_site_job('trade_link_url', '{"source":"db"}'::jsonb, 60000)$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
