-- Club wishlists: everything the others want to read, not only the overlaps.
--
-- Until now a book showed only when two people OTHER THAN YOU wanted it. That rule kept one
-- member's list from being read off book by book, but in a club of three it asked for all three
-- lists to agree: when two members wanted the same book, neither of them was told, and the page
-- stayed blank with every list in.
--
-- A member who brings a list and whose shelf you may already see (app.my_people(): their own
-- "Who can see my shelf" setting) has nothing to give away, because the same books are on their
-- profile. So a wish now shows when
--   * somebody who wants it lets you see their shelf, or
--   * two or more people besides you want it (which keeps lists from hidden shelves working the
--     way they did: they count toward what several want, and are never shown on their own).
-- Private copies stay out, and so does anyone you blocked or who blocked you.
--
-- app.club_wishes(club) holds that answer once. These read it:
--   * club_wishlist_overlap: books on two or more lists (the page's first card, the club page's
--     row, "Your clubs want these", and what an admin puts up for a vote);
--   * club_wishlist_books: every wish of the others, with what the suggestions need to say why
--     a book might suit you (src/lib/club-wishlists.ts);
--   * club_vote_books and start_round (20270329000200): what the club could vote on next.

-- `p_mine` adds the wishes only you have: no news on the wishlist page, but a vote is for your books too.
create function app.club_wishes(p_club uuid, p_mine boolean default false)
returns table (
  match_key text,
  book_id uuid,
  wanted_by uuid[],
  wanted_count integer,
  in_club boolean,
  nominated boolean,
  added_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  if not app.is_club_member(p_club) then
    return;
  end if;
  return query
    with open_shelves as materialized (
      select app.my_people() as user_id
    ),
    participants as (
      select w.user_id, w.collection_id
      from public.club_wishlists w
      join public.club_memberships m on m.club_id = w.club_id and m.user_id = w.user_id
      where w.club_id = p_club
        and not app.is_blocked_pair(auth.uid(), w.user_id)
    ),
    entries as (
      select p.user_id, ub.book_id, ub.created_at as added_at
      from participants p
      join public.user_books ub on ub.user_id = p.user_id
      where p.collection_id is null and ub.status = 'want_to_read' and not ub.private
      union all
      -- A custom shelf counts as a wishlist, minus anything already finished.
      select p.user_id, ub.book_id, cb.added_at
      from participants p
      join public.collection_books cb on cb.collection_id = p.collection_id
      join public.user_books ub on ub.id = cb.user_book_id and ub.user_id = p.user_id
      where p.collection_id is not null and ub.status <> 'finished' and not ub.private
    ),
    -- Every book we need a key for: wished-for, the club's own, and this round's.
    club_rows as (
      select cb.book_id from public.club_books cb where cb.club_id = p_club
    ),
    round_rows as (
      select n.book_id
      from public.round_nominations n
      join public.book_rounds r on r.id = n.round_id
      where r.club_id = p_club and r.status <> 'closed'
    ),
    all_books as (
      select b.id, b.cover_url, b.created_at,
        app.book_title_key(b.title, b.authors) as tk,
        app.book_work_key(b.open_library_id) as wk
      from public.books b
      where b.id in (select book_id from entries union select book_id from club_rows union select book_id from round_rows)
    ),
    -- An edition without a work id joins the work that shares its title and author.
    work_by_title as (
      select tk, min(wk) as wk from all_books where wk is not null group by tk
    ),
    keyed as (
      select a.*, coalesce(a.wk, wt.wk, 'tx:' || a.tk) as k
      from all_books a left join work_by_title wt on wt.tk = a.tk
    ),
    grouped as (
      select k.k,
        array_agg(distinct e.user_id) as wanted_by,
        count(distinct e.user_id)::int as n,
        -- Show the edition with a cover, else the oldest row.
        (array_agg(k.id order by (k.cover_url is null), k.created_at))[1] as book_id,
        max(e.added_at) filter (where o.user_id is not null or e.user_id = auth.uid()) as added_at
      from entries e
      join keyed k on k.id = e.book_id
      left join open_shelves o on o.user_id = e.user_id
      group by k.k
      having count(o.user_id) > 0
        or (p_mine and bool_or(e.user_id = auth.uid()))
        or count(distinct e.user_id) filter (where e.user_id is distinct from auth.uid()) >= 2
    )
    select g.k, g.book_id, g.wanted_by, g.n,
      exists (select 1 from club_rows c join keyed k on k.id = c.book_id where k.k = g.k),
      exists (select 1 from round_rows r join keyed k on k.id = r.book_id where k.k = g.k),
      g.added_at
    from grouped g;
end;
$$;

revoke execute on function app.club_wishes(uuid, boolean) from public, anon, authenticated;

create or replace function public.club_wishlist_overlap(p_club uuid, p_limit integer default 50)
returns table (
  match_key text, book_id uuid, title text, authors text[], cover_url text, wanted_by uuid[],
  wanted_count integer, in_club boolean, nominated boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select w.match_key, b.id, b.title, b.authors, b.cover_url, w.wanted_by, w.wanted_count, w.in_club, w.nominated
  from app.club_wishes(p_club) w
  join public.books b on b.id = w.book_id
  where w.wanted_count >= 2
  order by w.wanted_count desc, b.title
  limit greatest(1, least(coalesce(p_limit, 50), 200));
$$;

-- Newest wish first, so a member who adds a book sees it at the front of their row.
create function public.club_wishlist_books(p_club uuid, p_limit integer default 500)
returns table (
  match_key text, book_id uuid, title text, authors text[], cover_url text, wanted_by uuid[],
  wanted_count integer, in_club boolean, nominated boolean, page_count integer, isbn13 text,
  open_library_id text, subjects text[], series_name text, series_position numeric
)
language sql
stable
security definer
set search_path = ''
as $$
  select w.match_key, b.id, b.title, b.authors, b.cover_url, w.wanted_by, w.wanted_count, w.in_club, w.nominated,
    b.page_count, b.isbn13, b.open_library_id, b.subjects, b.series_name, b.series_position
  from app.club_wishes(p_club) w
  join public.books b on b.id = w.book_id
  order by w.added_at desc nulls last, b.title
  limit greatest(1, least(coalesce(p_limit, 500), 500));
$$;

revoke execute on function public.club_wishlist_books(uuid, integer) from public, anon;
grant execute on function public.club_wishlist_books(uuid, integer) to authenticated;

-- "Want to read" on a club's wishlist page should count there. Most members bring their Want to
-- read list, where it already does. For one who brought a shelf of their own, this puts their
-- copy on that shelf too. Runs with the caller's rights: it only ever reaches their own shelf.
create function public.put_on_club_wishlist(p_club uuid, p_book uuid)
returns void
language sql
security invoker
set search_path = ''
as $$
  insert into public.collection_books (collection_id, user_book_id)
  select w.collection_id, ub.id
  from public.club_wishlists w
  join public.user_books ub on ub.user_id = w.user_id and ub.book_id = p_book
  where w.club_id = p_club and w.user_id = auth.uid() and w.collection_id is not null
  on conflict do nothing;
$$;

revoke execute on function public.put_on_club_wishlist(uuid, uuid) from public, anon;
grant execute on function public.put_on_club_wishlist(uuid, uuid) to authenticated;
