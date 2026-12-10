-- Wishlist overlap: members bring a wishlist to a club, and the club sees which books
-- several of them want, ranked by how many. The top overlaps can seed a book round.
--
-- Bringing a wishlist is opt-in per club. A member picks their "Want to read" list or one
-- of their custom shelves. It works whatever their shelf_visibility is, because the club
-- never reads the list itself: club_wishlist_overlap() only returns books that at least
-- two members brought, so a book only one person wants is never shown to anyone.
--
-- The same book in different editions counts once. Books are matched on the Open Library
-- work id, then on a normalised title + first author's surname (which also folds an
-- edition without a work id into the work that has one). ISBNs are already one row each
-- (books_isbn13_key), so two people who added the same ISBN share a book row.

create table public.club_wishlists (
  club_id uuid not null references public.clubs (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  -- null = the member's "Want to read" list; otherwise one of their custom shelves.
  collection_id uuid references public.collections (id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (club_id, user_id)
);

create index club_wishlists_collection on public.club_wishlists (collection_id) where collection_id is not null;

create trigger club_wishlists_touch before update on public.club_wishlists
  for each row execute function app.touch_updated_at();

alter table public.club_wishlists enable row level security;

-- Members see who has brought a list (not what's on it).
create policy club_wishlists_select on public.club_wishlists for select to authenticated
  using (app.is_club_member(club_id) and not app.is_blocked_pair(auth.uid(), user_id));
create policy club_wishlists_insert_own on public.club_wishlists for insert to authenticated
  with check (
    user_id = auth.uid()
    and app.is_club_member(club_id)
    and (collection_id is null or exists (
      select 1 from public.collections c where c.id = collection_id and c.user_id = auth.uid()
    ))
  );
create policy club_wishlists_update_own on public.club_wishlists for update to authenticated
  using (user_id = auth.uid())
  with check (
    user_id = auth.uid()
    and app.is_club_member(club_id)
    and (collection_id is null or exists (
      select 1 from public.collections c where c.id = collection_id and c.user_id = auth.uid()
    ))
  );
create policy club_wishlists_delete_own on public.club_wishlists for delete to authenticated
  using (user_id = auth.uid());

grant select, insert, update, delete on public.club_wishlists to authenticated;
grant all on public.club_wishlists to service_role;

-- ---------------------------------------------------------------------------
-- Matching the same book across editions
-- ---------------------------------------------------------------------------

-- "The Name of the Wind: Kingkiller Chronicle, Book 1" by "Patrick Rothfuss"
--   -> 'nameofthewind|rothfuss'
create function app.book_title_key(p_title text, p_authors text[])
returns text
language sql
immutable
set search_path = ''
as $$
  select
    regexp_replace(
      regexp_replace(
        -- Drop a subtitle or series note: "Title: Subtitle", "Title (Series #1)".
        regexp_replace(lower(btrim(coalesce(p_title, ''))), '\s*[:(\[].*$', ''),
        '^(the|a|an)\s+', ''),
      '[^[:alnum:]]+', '', 'g')
    || '|' ||
    regexp_replace(
      lower(case
        -- "Rothfuss, Patrick" or "Patrick Rothfuss": keep the surname.
        when p_authors[1] like '%,%' then split_part(p_authors[1], ',', 1)
        else regexp_replace(btrim(coalesce(p_authors[1], '')), '^.*\s', '')
      end),
      '[^[:alnum:]]+', '', 'g');
$$;

-- Open Library work ids look like OL45804W; edition ids (…M) are per edition, so skip them.
create function app.book_work_key(p_open_library_id text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_open_library_id ~ '^OL[0-9]+W$' then 'ol:' || p_open_library_id end;
$$;

-- ---------------------------------------------------------------------------
-- Overlap
-- ---------------------------------------------------------------------------

create function public.club_wishlist_overlap(p_club uuid, p_limit int default 50)
returns table (
  match_key text,
  book_id uuid,
  title text,
  authors text[],
  cover_url text,
  wanted_by uuid[],
  wanted_count int,
  in_club boolean,
  nominated boolean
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
    with participants as (
      select w.user_id, w.collection_id
      from public.club_wishlists w
      join public.club_memberships m on m.club_id = w.club_id and m.user_id = w.user_id
      where w.club_id = p_club
        and not app.is_blocked_pair(auth.uid(), w.user_id)
    ),
    entries as (
      select p.user_id, ub.book_id
      from participants p
      join public.user_books ub on ub.user_id = p.user_id
      where p.collection_id is null and ub.status = 'want_to_read'
      union
      -- A custom shelf counts as a wishlist, minus anything already finished.
      select p.user_id, ub.book_id
      from participants p
      join public.collection_books cb on cb.collection_id = p.collection_id
      join public.user_books ub on ub.id = cb.user_book_id and ub.user_id = p.user_id
      where p.collection_id is not null and ub.status <> 'finished'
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
      select b.id, b.title, b.authors, b.cover_url, b.created_at,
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
        (array_agg(k.id order by (k.cover_url is null), k.created_at))[1] as book_id
      from entries e
      join keyed k on k.id = e.book_id
      group by k.k
      having count(distinct e.user_id) >= 2
    )
    select g.k, b.id, b.title, b.authors, b.cover_url, g.wanted_by, g.n,
      exists (select 1 from club_rows c join keyed k on k.id = c.book_id where k.k = g.k),
      exists (select 1 from round_rows r join keyed k on k.id = r.book_id where k.k = g.k)
    from grouped g
    join public.books b on b.id = g.book_id
    order by g.n desc, b.title
    limit greatest(1, least(coalesce(p_limit, 50), 200));
end;
$$;

revoke execute on function public.club_wishlist_overlap(uuid, int) from public, anon;
grant execute on function public.club_wishlist_overlap(uuid, int) to authenticated;

-- ---------------------------------------------------------------------------
-- Feeding the vote
-- ---------------------------------------------------------------------------

-- Nominations an admin adds from the overlap list don't use up their own nominations.
alter table public.round_nominations add column from_overlap boolean not null default false;

create or replace function app.round_nominations_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round public.book_rounds%rowtype;
  v_count int;
begin
  select * into v_round from public.book_rounds where id = new.round_id;
  if v_round.status <> 'nominating' then
    raise exception 'nominations are closed' using errcode = '42501';
  end if;
  new.nominated_by := auth.uid();
  -- Only nominate_wishlist_overlaps() sets this flag, for its own transaction.
  new.from_overlap := coalesce(current_setting('app.overlap_seed', true), '') = 'on';
  if new.from_overlap then
    return new;
  end if;
  select count(*) into v_count
  from public.round_nominations
  where round_id = new.round_id and nominated_by = auth.uid() and not from_overlap;
  if v_count >= v_round.nominations_per_member then
    raise exception 'you have used all your nominations' using errcode = '42501';
  end if;
  return new;
end;
$$;

-- Admins put the top overlaps up for a vote: into the open round if it's still taking
-- nominations, or a new round. Skips books the club already has or that are nominated.
-- Returns the round id.
create function public.nominate_wishlist_overlaps(
  p_club uuid,
  p_count int default 5,
  p_title text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round public.book_rounds%rowtype;
  v_added int := 0;
  v_row record;
begin
  if not app.is_club_admin(p_club) then
    raise exception 'only club admins can do that' using errcode = '42501';
  end if;
  if coalesce(p_count, 0) not between 1 and 10 then
    raise exception 'pick between 1 and 10 books' using errcode = '22023';
  end if;

  select * into v_round from public.book_rounds
  where club_id = p_club and status <> 'closed'
  for update;
  if found and v_round.status = 'voting' then
    raise exception 'voting is already open' using errcode = '42501';
  end if;
  if not found then
    insert into public.book_rounds (club_id, title, created_by)
    values (p_club, coalesce(nullif(btrim(p_title), ''), 'From our wishlists'), auth.uid())
    returning * into v_round;
  end if;

  perform set_config('app.overlap_seed', 'on', true);
  for v_row in
    select o.book_id, o.wanted_count
    from public.club_wishlist_overlap(p_club, 200) o
    where not o.in_club and not o.nominated
    order by o.wanted_count desc, o.title
    limit p_count
  loop
    insert into public.round_nominations (round_id, book_id, pitch)
    values (v_round.id, v_row.book_id, 'On ' || v_row.wanted_count || ' wishlists')
    on conflict (round_id, book_id) do nothing;
    v_added := v_added + 1;
  end loop;
  perform set_config('app.overlap_seed', 'off', true);

  if v_added = 0 then
    raise exception 'no overlaps to nominate yet' using errcode = '22023';
  end if;
  return v_round.id;
end;
$$;

revoke execute on function public.nominate_wishlist_overlaps(uuid, int, text) from public, anon;
grant execute on function public.nominate_wishlist_overlaps(uuid, int, text) to authenticated;
