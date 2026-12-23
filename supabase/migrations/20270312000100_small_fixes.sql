-- Small fixes (2026-12-23), from the weekly audit of 2026-12-20.
--
-- 1. A race to finish a book no longer shows how far along the other reader is while they keep
--    that book private. my_duels() answers null for that side's score (and only that side: you
--    always see your own); a race they won still says so. The scores also leave what the Data
--    API reads straight from the table; "Download my data" gets its duels, with the same rule,
--    from my_duel_history().
-- 2. A page count too small to be a book's pages is no page count. Open Library counts the
--    discs of an audiobook or the volumes of a set as "pages", so an edition of The 7½ Deaths
--    of Evelyn Hardcastle had 1. The catalog now keeps none (comics aside: an issue can be
--    that short), so the next good source fills it in.

-- 1 ---------------------------------------------------------------------------------------

-- One side's score as the signed-in reader may see it: counted now while the duel runs, as
-- settled after. Null when it's the other side's, in a race on a book they keep private.
create function app.duel_score_shown(p_duel public.duels, p_side uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_duel.metric = 'finish'
      and p_side is distinct from (select auth.uid())
      and p_duel.winner_id is distinct from p_side
      and app.keeps_private(p_side, p_duel.book_id) then null
    when p_duel.status = 'active' then app.duel_score(p_duel, p_side)
    when p_side = p_duel.challenger_id then p_duel.challenger_score
    else p_duel.opponent_score
  end;
$$;

revoke execute on function app.duel_score_shown(public.duels, uuid) from public, anon, authenticated;

-- As in 20270105000100_competition.sql, with the scores through duel_score_shown.
create or replace function public.my_duels()
returns table (
  id uuid,
  challenger_id uuid,
  opponent_id uuid,
  metric text,
  book_id uuid,
  length_days int,
  status text,
  created_at timestamptz,
  starts_at timestamptz,
  ends_at timestamptz,
  finished_at timestamptz,
  challenger_score numeric,
  opponent_score numeric,
  winner_id uuid
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    return;
  end if;
  perform app.settle_duels(v_user);
  return query
    select d.id, d.challenger_id, d.opponent_id, d.metric, d.book_id, d.length_days, d.status,
      d.created_at, d.starts_at, d.ends_at, d.finished_at,
      app.duel_score_shown(d, d.challenger_id),
      app.duel_score_shown(d, d.opponent_id),
      d.winner_id
    from public.duels d
    where v_user in (d.challenger_id, d.opponent_id)
      and not app.is_blocked_pair(d.challenger_id, d.opponent_id)
      and (
        d.status in ('pending', 'active')
        or (d.status = 'finished' and d.finished_at > now() - interval '30 days')
      )
    order by
      case d.status when 'pending' then 0 when 'active' then 1 else 2 end,
      coalesce(d.finished_at, d.ends_at, d.created_at) desc
    limit 40;
end;
$$;

-- Every duel you were in, oldest first, for "Download my data". Who may see a duel at all is
-- the table's own rule (duels_select).
create function public.my_duel_history()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(entry order by created_at), '[]'::jsonb)
  from (
    select d.created_at, jsonb_build_object(
      'metric', d.metric, 'length_days', d.length_days, 'status', d.status,
      'created_at', d.created_at, 'starts_at', d.starts_at, 'ends_at', d.ends_at, 'finished_at', d.finished_at,
      'challenger_id', d.challenger_id, 'opponent_id', d.opponent_id,
      'challenger_score', app.duel_score_shown(d, d.challenger_id),
      'opponent_score', app.duel_score_shown(d, d.opponent_id),
      'winner_id', d.winner_id,
      'book', case when b.id is not null then jsonb_build_object('title', b.title, 'authors', b.authors, 'isbn13', b.isbn13) end
    ) as entry
    from public.duels d
    left join public.books b on b.id = d.book_id
    where (select auth.uid()) in (d.challenger_id, d.opponent_id)
      and not app.is_blocked_pair(d.challenger_id, d.opponent_id)
    order by d.created_at
    limit 1000
  ) mine;
$$;

revoke execute on function public.my_duel_history() from public, anon;
grant execute on function public.my_duel_history() to authenticated;

revoke select (challenger_score, opponent_score) on public.duels from authenticated;

-- 2 ---------------------------------------------------------------------------------------

-- As in 20270125000100_catalog_integrity.sql, with the page count checked too. Eight pages is
-- the shortest book there is: one folded sheet (MIN_BOOK_PAGES in src/domain/book-search.ts).
create or replace function app.books_clean_catalog_fields()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.cover_url is not null and not app.is_catalog_cover(new.cover_url) then
    new.cover_url := null;
  end if;
  if new.isbn13 is not null and new.isbn13 !~ '^[0-9]{13}$' then
    new.isbn13 := null;
  end if;
  if new.open_library_id is not null and new.open_library_id !~ '^OL[0-9]{1,12}[WM]$' then
    new.open_library_id := null;
  end if;
  if new.google_books_id is not null and new.google_books_id !~ '^[A-Za-z0-9_-]{4,40}$' then
    new.google_books_id := null;
  end if;
  if new.page_count < 8 and new.comic_kind is null then
    new.page_count := null;
  end if;
  return new;
end;
$$;

drop trigger books_clean_catalog_fields on public.books;
create trigger books_clean_catalog_fields
  before insert or update of cover_url, isbn13, open_library_id, google_books_id, page_count on public.books
  for each row execute function app.books_clean_catalog_fields();

-- Copies that took such a count from the catalog use the catalog's again (a count someone typed
-- for their own copy differs from it, and stays).
update public.user_books ub set total_pages = null
from public.books b
where b.id = ub.book_id and b.comic_kind is null and b.page_count < 8 and ub.total_pages = b.page_count;

update public.books set page_count = null where page_count < 8 and comic_kind is null;
update public.book_titles set page_count = null where page_count < 8;

-- That edition is an audiobook with no pages of its own: 480, as on the catalog's print entry
-- for the same book.
update public.books set page_count = 480
where open_library_id = 'OL31169989W' and page_count is null;
