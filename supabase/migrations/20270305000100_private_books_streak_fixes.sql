-- Private books and fixing a missed streak day (research pick 7, 2026-12-19).
--
-- Private books. A reader can keep one copy to themselves: nobody else sees the book, its
-- progress, logs, rating, review, shelves, quotes or "Reading now", on profiles, bookcases,
-- feeds, club pages, book pages, suggestions or buddy reads. The reader's own numbers still
-- count it everywhere they are shown (streak, books this year, goal, stamps, portrait, league
-- pages): the numbers never name a book. Row-level security does the hiding for plain reads,
-- and every security definer function that hands out other readers' books checks the flag.
--
-- Fixing a missed day. A reader who read but forgot to log can mark a day from the past week
-- as read, up to four days in any 30. A fixed day keeps a streak going (the profile, club
-- board, Stats, share pictures and the On a roll stamp) and adds nothing else: no pages, no
-- reading days, rings, league or duels.

alter table public.user_books add column private boolean not null default false;

-- Private copies are few; the policies below look them up as a set once per statement.
create index user_books_private_idx on public.user_books (user_id, book_id) where private;

-- Other readers' private copies. Security definer because a policy's own subquery would be
-- filtered by the very policy that hides them.
create function app.hidden_copies()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select ub.id from public.user_books ub
  where ub.private and ub.user_id is distinct from (select auth.uid());
$$;

create function app.hidden_books()
returns table (user_id uuid, book_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select ub.user_id, ub.book_id from public.user_books ub
  where ub.private and ub.user_id is distinct from (select auth.uid());
$$;

-- Whether p_user keeps their copy of p_book (any edition of it) private.
create function app.keeps_private(p_user uuid, p_book uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = p_user and ub.private
      and (ub.book_id = p_book or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key(p_book))
  );
$$;

revoke execute on function app.hidden_copies() from public, anon;
revoke execute on function app.hidden_books() from public, anon;
revoke execute on function app.keeps_private(uuid, uuid) from public, anon;
grant execute on function app.hidden_copies() to authenticated;
grant execute on function app.hidden_books() to authenticated;
grant execute on function app.keeps_private(uuid, uuid) to authenticated;

alter policy user_books_select on public.user_books
  using (user_id = (select auth.uid()) or (not private and user_id in (select app.visible_readers())));

alter policy progress_select on public.progress_events
  using (
    user_id = (select auth.uid())
    or (user_id in (select app.visible_readers()) and user_book_id not in (select app.hidden_copies()))
  );

alter policy collection_books_select on public.collection_books
  using (
    exists (select 1 from public.collections c where c.id = collection_books.collection_id and app.can_see_reader(c.user_id))
    and user_book_id not in (select app.hidden_copies())
  );

alter policy quotes_select on public.quotes
  using (
    user_id = (select auth.uid())
    or (
      visibility = 'shelf'
      and user_id in (select app.visible_readers())
      and (user_id, book_id) not in (select h.user_id, h.book_id from app.hidden_books() h)
      and percent <= coalesce((select p.pos from app.my_book_positions() p where p.k = app.book_key(quotes.book_id)), 100)
    )
  );

alter policy reading_presence_select on public.reading_presence
  using (
    user_id = (select auth.uid())
    or (
      app.can_see_reader(user_id) and app.shows_reading_now(user_id)
      and (user_id, book_id) not in (select h.user_id, h.book_id from app.hidden_books() h)
    )
  );

-- Making a book private takes it off "Reading now" straight away.
create function app.user_books_private_presence()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.private and not old.private then
    delete from public.reading_presence where user_id = new.user_id and book_id = new.book_id;
  end if;
  return null;
end;
$$;

create trigger user_books_private_presence
  after update of private on public.user_books
  for each row execute function app.user_books_private_presence();

-- Days the reader marked as read after the fact. Only the owner reads them; the functions
-- that work out streaks for others read them as security definer.
create table public.streak_fixes (
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  day date not null,
  created_at timestamptz not null default now(),
  primary key (user_id, day)
);

alter table public.streak_fixes enable row level security;

create policy streak_fixes_select_own on public.streak_fixes for select to authenticated
  using (user_id = (select auth.uid()));

grant select on public.streak_fixes to authenticated;

-- How far back a day can be fixed, and how many fixed days any 30 days may hold.
create function app.streak_fix_limits()
returns table (days_back int, per_30_days int)
language sql
immutable
set search_path = ''
as $$
  select 7, 4;
$$;

-- Mark a day from the past week as read. p_tz is the reader's time zone, for "today".
create function public.fix_streak_day(p_day date, p_tz text default 'UTC')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_today date;
  v_back int;
  v_cap int;
begin
  if v_me is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select l.days_back, l.per_30_days into v_back, v_cap from app.streak_fix_limits() l;
  v_today := (now() at time zone coalesce(nullif(p_tz, ''), 'UTC'))::date;
  if p_day is null or p_day >= v_today then
    raise exception 'not_past' using errcode = '22023', hint = 'Pick a day before today.';
  end if;
  if p_day < v_today - v_back then
    raise exception 'too_old' using errcode = '22023', hint = 'You can fix a day from the past week.';
  end if;
  if exists (select 1 from public.streak_fixes f where f.user_id = v_me and f.day = p_day) then
    return;
  end if;
  -- One at a time, so two taps can't both squeeze under the cap.
  perform pg_advisory_xact_lock(hashtext('streak_fixes:' || v_me::text));
  if (select count(*) from public.streak_fixes f where f.user_id = v_me and f.day > v_today - 30) >= v_cap then
    raise exception 'no_fixes_left' using errcode = 'P0001', hint = 'You can fix up to 4 days in any 30.';
  end if;
  insert into public.streak_fixes (user_id, day) values (v_me, p_day) on conflict do nothing;
end;
$$;

-- Take a fixed day back.
create function public.unfix_streak_day(p_day date)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.streak_fixes where user_id = (select auth.uid()) and day = p_day;
$$;

revoke execute on function public.fix_streak_day(date, text) from public, anon;
revoke execute on function public.unfix_streak_day(date) from public, anon;
grant execute on function public.fix_streak_day(date, text) to authenticated;
grant execute on function public.unfix_streak_day(date) to authenticated;

-- Friends and clubmates who have the book: never someone whose copy is private.
CREATE OR REPLACE FUNCTION public.book_people(p_book uuid)
 RETURNS TABLE(user_id uuid, username text, display_name text, avatar_url text, status public.shelf_status, progress_percent numeric, format public.reading_format, rating integer, is_friend boolean, updated_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with target as (
    select app.book_match_key(b.open_library_id, b.title, b.authors) as k
    from public.books b
    where b.id = p_book
  ),
  mine as (
    select ub.user_id, ub.status, ub.progress_percent, ub.format, ub.rating, ub.updated_at, ub.book_id
    from public.user_books ub
    where auth.uid() is not null
      and ub.user_id <> auth.uid()
      and not ub.private
      and ub.user_id in (select app.visible_readers())
      and (app.are_friends(auth.uid(), ub.user_id) or app.shares_club(auth.uid(), ub.user_id))
  ),
  rows as (
    select distinct on (m.user_id) m.*
    from mine m
    join public.books b on b.id = m.book_id
    where m.book_id = p_book
       or app.book_match_key(b.open_library_id, b.title, b.authors) = (select k from target)
    -- One row per person: the copy they have got furthest with.
    order by m.user_id, (m.status = 'finished') desc, m.progress_percent desc, m.updated_at desc
  )
  select r.user_id, p.username, p.display_name, p.avatar_url, r.status,
    case when r.status = 'finished' then 100 else r.progress_percent end,
    r.format, r.rating::int, app.are_friends(auth.uid(), r.user_id), r.updated_at
  from rows r
  join public.profiles p on p.id = r.user_id
  order by r.updated_at desc
  limit 60;
$function$;

-- What readers say about a book: a private copy's rating, moods and pace stay out.
CREATE OR REPLACE FUNCTION public.book_reader_stats(p_book uuid)
 RETURNS TABLE(ratings_count integer, average_rating numeric, readers integer, moods text[], pace text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with target as (
    select app.book_match_key(b.open_library_id, b.title, b.authors) as k
    from public.books b where b.id = p_book
  ),
  editions as (
    select b.id from public.books b, target t
    where b.id = p_book
      or app.book_match_key(b.open_library_id, b.title, b.authors) = t.k
  ),
  rows as (
    select ub.* from public.user_books ub
    where ub.book_id in (select id from editions)
      and ub.status <> 'want_to_read'
  ),
  counted as (
    select r.* from rows r
    join public.profiles p on p.id = r.user_id
    where r.user_id <> auth.uid()
      and not r.private
      and p.created_at <= now() - interval '7 days'
      and app.shelf_visibility(r.user_id) <> 'only_me'
  ),
  rated as (select rating from counted where rating is not null),
  mood_counts as (
    select m, count(*) as c from counted, unnest(counted.moods) as m group by m having count(*) >= 3
  ),
  pace_counts as (
    select pace, count(*) as c from counted where pace is not null group by pace having count(*) >= 3
  )
  select
    (select count(*)::int from rated),
    case when (select count(*) from rated) >= 3 then (select round(avg(rating) / 2.0, 1) from rated) end,
    (select count(distinct user_id)::int from rows),
    coalesce((select array_agg(m order by c desc, m) from (select * from mood_counts order by c desc, m limit 3) x), '{}'),
    (select pace::text from pace_counts order by c desc, pace limit 1)
  where auth.uid() is not null;
$function$;

-- Books your people loved: never from a private copy.
CREATE OR REPLACE FUNCTION public.friends_loved(p_limit integer DEFAULT 20)
 RETURNS TABLE(match_key text, book_id uuid, title text, authors text[], cover_url text, page_count integer, isbn13 text, open_library_id text, subjects text[], lovers jsonb, lover_count integer, average_rating numeric, moods text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  if auth.uid() is null then
    return;
  end if;
  return query
    with mine as (
      select k from app.my_known_keys() where k is not null
    ),
    loves as (
      select ub.user_id, ub.book_id, ub.rating, ub.moods, coalesce(ub.reviewed_at, ub.updated_at) as at,
        app.book_match_key(b.open_library_id, b.title, b.authors) as k,
        'tx:' || app.book_title_key(b.title, b.authors) as tk
      from public.user_books ub
      join public.books b on b.id = ub.book_id
      where ub.user_id <> auth.uid()
        and ub.rating >= 8
        and not ub.private
        -- Your people: friends and clubmates, and only if their shelf is visible to you.
        and (app.are_friends(auth.uid(), ub.user_id) or app.shares_club(auth.uid(), ub.user_id))
        and ub.user_id in (select app.visible_readers())
    ),
    -- Skip what the reader has or turned down; an edition without a work id still
    -- matches their copy by title.
    fresh as (
      select l.* from loves l
      where l.k not in (select k from mine) and l.tk not in (select k from mine)
    ),
    grouped as (
      select f.k,
        (array_agg(f.book_id order by f.rating desc, f.at desc))[1] as book_id,
        count(distinct f.user_id)::int as n,
        round(avg(f.rating) / 2.0, 1) as avg_stars,
        max(f.at) as latest,
        jsonb_agg(jsonb_build_object(
          'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url,
          'rating', f.rating
        ) order by f.rating desc, f.at desc) as lovers
      from fresh f
      join public.profiles p on p.id = f.user_id
      group by f.k
    ),
    mood_counts as (
      select f.k, m, count(*) as c
      from fresh f, unnest(f.moods) as m
      group by f.k, m
    )
    select g.k, b.id, b.title, b.authors, b.cover_url, b.page_count, b.isbn13, b.open_library_id, b.subjects,
      g.lovers, g.n, g.avg_stars,
      coalesce((select array_agg(mc.m order by mc.c desc, mc.m) from (
        select * from mood_counts where mood_counts.k = g.k order by c desc, m limit 3
      ) mc), '{}')
    from grouped g
    join public.books b on b.id = g.book_id
    order by g.n desc, g.avg_stars desc, g.latest desc
    limit greatest(1, least(coalesce(p_limit, 20), 60));
end;
$function$;

-- Who wants or loved a book, for suggestions: never from a private copy.
CREATE OR REPLACE FUNCTION public.people_signals()
 RETURNS TABLE(match_key text, title_key text, wants jsonb, loved jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with rows as (
    select ub.user_id, ub.status, ub.rating,
      app.book_match_key(b.open_library_id, b.title, b.authors) as k,
      'tx:' || app.book_title_key(b.title, b.authors) as tk
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where auth.uid() is not null
      and ub.user_id <> auth.uid()
      and (ub.status = 'want_to_read' or ub.rating >= 8)
      and not ub.private
      and (app.are_friends(auth.uid(), ub.user_id) or app.shares_club(auth.uid(), ub.user_id))
      and ub.user_id in (select app.visible_readers())
  )
  select r.k, min(r.tk),
    coalesce(jsonb_agg(distinct jsonb_build_object('username', p.username, 'display_name', p.display_name))
      filter (where r.status = 'want_to_read'), '[]'),
    coalesce(jsonb_agg(distinct jsonb_build_object('username', p.username, 'display_name', p.display_name, 'rating', r.rating))
      filter (where r.rating >= 8), '[]')
  from rows r
  join public.profiles p on p.id = r.user_id
  group by r.k
  limit 2000;
$function$;

-- Club wishlist overlap: a private copy isn't on anyone's wishlist.
CREATE OR REPLACE FUNCTION public.club_wishlist_overlap(p_club uuid, p_limit integer DEFAULT 50)
 RETURNS TABLE(match_key text, book_id uuid, title text, authors text[], cover_url text, wanted_by uuid[], wanted_count integer, in_club boolean, nominated boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      where p.collection_id is null and ub.status = 'want_to_read' and not ub.private
      union
      -- A custom shelf counts as a wishlist, minus anything already finished.
      select p.user_id, ub.book_id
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
      having count(distinct e.user_id) filter (where e.user_id is distinct from auth.uid()) >= 2
    )
    select g.k, b.id, b.title, b.authors, b.cover_url, g.wanted_by, g.n,
      exists (select 1 from club_rows c join keyed k on k.id = c.book_id where k.k = g.k),
      exists (select 1 from round_rows r join keyed k on k.id = r.book_id where k.k = g.k)
    from grouped g
    join public.books b on b.id = g.book_id
    order by g.n desc, b.title
    limit greatest(1, least(coalesce(p_limit, 50), 200));
end;
$function$;

-- A profile's Top 8, theme book, featured review and featured shelf leave out private books
-- for everyone but the owner.
CREATE OR REPLACE FUNCTION public.profile_space(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_me uuid := auth.uid();
  v_page public.profile_pages;
  v_books boolean;
begin
  if v_me is null or p_user is null then
    return null;
  end if;
  if p_user <> v_me and app.is_blocked_pair(v_me, p_user) then
    return null;
  end if;
  if not exists (select 1 from public.profiles where id = p_user) then
    return null;
  end if;
  select * into v_page from public.profile_pages where user_id = p_user;
  v_books := app.can_see_reader(p_user);
  return jsonb_build_object(
    'status', case
      when v_page.status_text is not null and (v_page.status_pinned or v_page.status_set_at > now() - interval '7 days')
        then jsonb_build_object('text', v_page.status_text, 'set_at', v_page.status_set_at, 'pinned', v_page.status_pinned)
    end,
    'theme', jsonb_build_object(
      'backdrop', coalesce(v_page.backdrop, 'glow'),
      'accent', coalesce(v_page.accent, 'cream'),
      'font', coalesce(v_page.heading_font, 'serif'),
      'accent_color', v_page.accent_color,
      'backdrop_color', v_page.backdrop_color
    ),
    'shows_books', v_books,
    'top_books', case when v_books then coalesce((
      select jsonb_agg(app.profile_book_json(p_user, t.book_id) order by t.position)
      from public.top_books t where t.user_id = p_user
        and (p_user = v_me or not app.keeps_private(p_user, t.book_id))
    ), '[]'::jsonb) else '[]'::jsonb end,
    'theme_book', case when v_books and v_page.theme_book_id is not null
        and (p_user = v_me or not app.keeps_private(p_user, v_page.theme_book_id))
      then app.profile_book_json(p_user, v_page.theme_book_id) || jsonb_build_object('note', v_page.theme_note)
    end,
    'panels', jsonb_build_object(
      'order', to_jsonb(coalesce(v_page.panel_order, '{}')),
      'hidden', to_jsonb(coalesce(v_page.panels_hidden, '{}'))
    ),
    'favorites', jsonb_build_object(
      'authors', to_jsonb(coalesce(v_page.favorite_authors, '{}')),
      'series', to_jsonb(coalesce(v_page.favorite_series, '{}'))
    ),
    'prompts', coalesce(v_page.prompts, '[]'::jsonb),
    -- The review they chose, while it still has words.
    'featured_review', case when v_books and v_page.featured_review_id is not null then (
      select app.profile_book_json(p_user, ub.book_id) || jsonb_build_object(
        'rating', ub.rating,
        'review', ub.review,
        'has_spoilers', ub.review_has_spoilers,
        'reviewed_at', ub.reviewed_at
      )
      from public.user_books ub
      where ub.id = v_page.featured_review_id and ub.user_id = p_user and ub.review is not null
        and (p_user = v_me or not ub.private)
    ) end,
    -- The shelf they chose: its name, how many books, and the first twelve in their order.
    'featured_shelf', case when v_books and v_page.featured_collection_id is not null then (
      select jsonb_build_object(
        'id', c.id,
        'name', c.name,
        'description', c.description,
        'count', (
          select count(*) from public.collection_books cb
          join public.user_books ub on ub.id = cb.user_book_id
          where cb.collection_id = c.id and (p_user = v_me or not ub.private)
        ),
        'books', coalesce((
          select jsonb_agg(app.profile_book_json(p_user, first.book_id) order by first.position, first.added_at desc)
          from (
            select ub.book_id, cb.position, cb.added_at
            from public.collection_books cb
            join public.user_books ub on ub.id = cb.user_book_id
            where cb.collection_id = c.id and (p_user = v_me or not ub.private)
            order by cb.position, cb.added_at desc
            limit 12
          ) first
        ), '[]'::jsonb)
      )
      from public.collections c
      where c.id = v_page.featured_collection_id and c.user_id = p_user
    ) end
  );
end;
$function$;

-- A profile's quotes: a shared quote from a private book shows only to its owner.
CREATE OR REPLACE FUNCTION public.reader_quotes(p_user uuid, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with theirs as (
    select q.*, q.user_id = auth.uid() as mine
    from public.quotes q
    where auth.uid() is not null
      and q.user_id = p_user
      and (
        q.user_id = auth.uid()
        or (q.visibility = 'shelf' and q.user_id in (select app.visible_readers())
            and not app.keeps_private(q.user_id, q.book_id))
      )
  ),
  -- Where the person looking is in each of those books: one lookup per book, not per quote.
  places as (
    select d.book_id, (select p.pos from app.my_book_positions() p where p.k = app.book_key(d.book_id)) as pos
    from (select distinct t.book_id from theirs t) d
  ),
  found as (
    select t.*, pl.pos from theirs t join places pl on pl.book_id = t.book_id
  ),
  shown as (
    select f.* from found f where f.mine or f.percent <= coalesce(f.pos, 100)
  )
  select jsonb_build_object(
    'total', (select count(*) from shown),
    'locked_count', (select count(*) from found f where not f.mine and f.percent > coalesce(f.pos, 100)),
    'quotes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id,
        'user_id', o.user_id,
        'book_id', o.book_id,
        'book_title', b.title,
        'book_authors', b.authors,
        'book_cover_url', coalesce(ub.cover_url, b.cover_url),
        'body', o.body,
        'note', o.note,
        'percent', o.percent,
        'place_label', o.place_label,
        'visibility', o.visibility,
        'pinned', o.pinned_at is not null,
        'source', o.source,
        'created_at', o.created_at,
        'mine', o.mine,
        'covered', not o.mine and o.pos is null
      ) order by o.pinned_at desc nulls last, o.created_at desc)
      from (
        select * from shown order by pinned_at desc nulls last, created_at desc
        limit greatest(1, least(p_limit, 200))
      ) o
      join public.books b on b.id = o.book_id
      left join public.user_books ub on ub.user_id = o.user_id and ub.book_id = o.book_id
    ), '[]'::jsonb)
  );
$function$;

-- Buddy reads: a reader who made the book private shows no place to the others.
CREATE OR REPLACE FUNCTION app.buddy_read_json(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'id', br.id,
    'created_at', br.created_at,
    'ended', br.ended_at is not null,
    'my_status', me.status,
    'invited_by', (select app.display_name_of(me.invited_by)),
    'book', jsonb_build_object(
      'id', b.id, 'title', b.title, 'authors', b.authors,
      'cover_url', coalesce(
        (select ub.cover_url from public.user_books ub where ub.user_id = auth.uid() and ub.book_id = b.id),
        b.cover_url
      )
    ),
    'members', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url,
          'status', m.status,
          -- Progress is shared between readers who have both joined, and with nobody else.
          'percent', case when me.status = 'joined' and m.status = 'joined'
              and (m.user_id = auth.uid() or not app.keeps_private(m.user_id, br.book_id))
            then coalesce(app.reader_position(m.user_id, br.book_id), 0) end
        )
        order by (m.user_id = auth.uid()) desc, (m.status = 'joined') desc, p.display_name
      )
      from public.buddy_read_members m
      join public.profiles p on p.id = m.user_id
      where m.buddy_read_id = br.id and m.status in ('invited', 'joined')
        and not app.is_blocked_pair(auth.uid(), m.user_id)
    ), '[]'::jsonb)
  )
  from public.buddy_reads br
  join public.books b on b.id = br.book_id
  join public.buddy_read_members me
    on me.buddy_read_id = br.id and me.user_id = auth.uid() and me.status in ('invited', 'joined')
  where br.id = p_id;
$function$;

-- No cheering a log from a private book: to anyone else it isn't there.
CREATE OR REPLACE FUNCTION app.cheers_fill()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
begin
  if new.user_achievement_id is not null then
    -- Only achievements earned along the way, not the backfill.
    select ua.user_id into v_owner from public.user_achievements ua
    where ua.id = new.user_achievement_id and not ua.backfilled;
  else
    select e.user_id into v_owner from public.progress_events e
    join public.user_books ub on ub.id = e.user_book_id
    where e.id = new.progress_event_id and (not ub.private or e.user_id = auth.uid());
  end if;
  if v_owner is null or not app.can_see_reader(v_owner) then
    raise exception 'progress not found' using errcode = '42501';
  end if;
  if v_owner = auth.uid() then
    raise exception 'you can''t cheer your own progress' using errcode = '22023';
  end if;
  new.to_user := v_owner;
  return new;
end;
$function$;

-- A log on a private book never lights up "Reading now".
CREATE OR REPLACE FUNCTION app.progress_events_presence()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_at timestamptz := least(new.created_at, now());
begin
  if new.source <> 'manual' or new.created_at < now() - interval '15 minutes' then
    return null;
  end if;
  if not app.shows_reading_now(new.user_id)
    or exists (select 1 from public.user_books ub where ub.id = new.user_book_id and ub.private) then
    return null;
  end if;
  if new.percent >= 100 then
    delete from public.reading_presence
    where user_id = new.user_id and book_id = new.book_id and via = 'log';
    return null;
  end if;
  insert into public.reading_presence as p (user_id, book_id, started_at, updated_at, via)
  values (new.user_id, new.book_id, v_at, v_at, 'log')
  on conflict (user_id) do update
    set book_id = excluded.book_id,
        started_at = case
          when p.via = 'log' and p.book_id = excluded.book_id and p.updated_at >= excluded.updated_at - interval '15 minutes'
          then p.started_at
          else excluded.started_at
        end,
        updated_at = excluded.updated_at,
        via = 'log'
    -- Leave an open reader alone, and never let an older log move presence back in time.
    where not (p.via = 'reader' and p.updated_at > now() - interval '5 minutes')
      and p.updated_at <= excluded.updated_at;
  return null;
end;
$function$;

-- The reader's heartbeat for a private book clears "Reading now" instead of showing it.
CREATE OR REPLACE FUNCTION public.set_reading_now(p_book uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_book is null or not app.shows_reading_now(auth.uid())
    or app.keeps_private(auth.uid(), p_book) then
    delete from public.reading_presence where user_id = auth.uid();
    return;
  end if;
  insert into public.reading_presence (user_id, book_id, via)
  values (auth.uid(), p_book, 'reader')
  on conflict (user_id) do update
    set book_id = excluded.book_id,
        -- A new book, a gap of 10+ minutes, or coming from a log starts a new sitting.
        started_at = case
          when public.reading_presence.book_id <> excluded.book_id
            or public.reading_presence.updated_at < now() - interval '10 minutes'
            or public.reading_presence.via <> 'reader'
          then now()
          else public.reading_presence.started_at
        end,
        updated_at = now(),
        via = 'reader';
  -- The heartbeat comes every couple of minutes; a minute's precision is plenty.
  update public.user_books
  set last_active_at = now()
  where user_id = auth.uid() and book_id = p_book
    and (last_active_at is null or last_active_at < now() - interval '1 minute');
end;
$function$;

-- A profile's reading panel. Security definer, so a private book still counts in the numbers
-- (it is never named here) and fixed days keep the streak; app.can_see_reader still decides
-- who gets an answer.
CREATE OR REPLACE FUNCTION public.reader_summary(p_user uuid, p_tz text DEFAULT 'UTC'::text)
 RETURNS TABLE(books_this_year integer, books_all_time integer, streak integer, days_this_week integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with today as (
    select (now() at time zone p_tz)::date as d
  ),
  days as (
    select distinct (e.created_at at time zone p_tz)::date as d
    from public.progress_events e
    where e.user_id = p_user
      and e.source not in ('goodreads', 'storygraph', 'hardcover')
      and e.created_at > now() - interval '400 days'
  ),
  -- A fixed day keeps the streak going and counts for nothing else.
  streak_days as (
    select d.d from days d
    union
    select f.day from public.streak_fixes f where f.user_id = p_user
  ),
  runs as (
    -- Consecutive days share the same anchor (gaps and islands).
    select d.d, d.d + (row_number() over (order by d.d desc))::int as anchor
    from streak_days d
  ),
  latest as (
    select r.anchor, r.d from runs r order by r.d desc limit 1
  )
  select
    (
      select count(*)::int
      from public.user_books ub, today t
      where ub.user_id = p_user
        and ub.status = 'finished'
        and ub.finished_on is not null
        and app.counts_as_book(ub.book_id)
        and extract(year from ub.finished_on) = extract(year from t.d)
    ),
    (
      select count(*)::int
      from public.user_books ub
      where ub.user_id = p_user and ub.status = 'finished' and app.counts_as_book(ub.book_id)
    ),
    coalesce(
      (
        select case when l.d >= t.d - 1 then (select count(*)::int from runs r where r.anchor = l.anchor) else 0 end
        from latest l, today t
      ),
      0
    ),
    (select count(*)::int from days d, today t where d.d > t.d - 7)
  where app.can_see_reader(p_user);
$function$;

-- A club's board. Security definer for the same reason as reader_summary; members are still
-- limited to readers app.visible_readers() lets you see.
CREATE OR REPLACE FUNCTION public.club_leaderboard(p_club uuid, p_tz text DEFAULT 'UTC'::text)
 RETURNS TABLE(user_id uuid, days_this_week integer, books_this_year integer, streak integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with members as (
    select m.user_id from public.club_memberships m
    where m.club_id = p_club
      -- Members whose reading you can't see are left out rather than shown as zeros.
      and m.user_id in (select app.visible_readers())
  ),
  today as (
    select (now() at time zone p_tz)::date as d
  ),
  days as (
    select distinct e.user_id, (e.created_at at time zone p_tz)::date as d
    from public.progress_events e
    join members using (user_id)
    where e.source not in ('goodreads', 'storygraph', 'hardcover')
      and e.created_at > now() - interval '400 days'
  ),
  -- A fixed day keeps the streak going and counts for nothing else.
  streak_days as (
    select d.user_id, d.d from days d
    union
    select f.user_id, f.day from public.streak_fixes f join members using (user_id)
  ),
  runs as (
    -- Consecutive days share the same anchor (gaps and islands).
    select d.user_id, d.d,
      d.d + (row_number() over (partition by d.user_id order by d.d desc))::int as anchor,
      max(d.d) over (partition by d.user_id) as last_d
    from streak_days d
  ),
  streaks as (
    -- The latest day has row_number 1, so its run's anchor is last_d + 1.
    select r.user_id,
      case
        when max(r.last_d) >= (select t.d from today t) - 1 then (count(*) filter (where r.anchor = r.last_d + 1))::int
        else 0
      end as streak
    from runs r
    group by r.user_id
  ),
  week as (
    select d.user_id, count(*)::int as n
    from days d, today t
    where d.d > t.d - 7
    group by d.user_id
  )
  select
    m.user_id,
    coalesce(w.n, 0),
    (
      select count(*)::int
      from public.user_books ub, today t
      where ub.user_id = m.user_id
        and ub.status = 'finished'
        and ub.finished_on is not null
        and app.counts_as_book(ub.book_id)
        and extract(year from ub.finished_on) = extract(year from t.d)
    ),
    coalesce(s.streak, 0)
  from members m
  left join streaks s on s.user_id = m.user_id
  left join week w on w.user_id = m.user_id;
$function$;

-- Stamps: fixed days count toward On a roll (the streak stamp).
CREATE OR REPLACE FUNCTION app.reading_achievement_values(p_user uuid, p_tz text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with shelf as (
    select ub.*,
      coalesce(ub.total_pages, b.page_count) as known_pages,
      coalesce(ub.total_pages, b.page_count, 300) as pages,
      b.published_year,
      b.series_slug,
      b.series_count,
      b.series_position,
      b.comic_kind
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = p_user
  ),
  finished as (
    select * from shelf where status = 'finished'
  ),
  -- Each event's credit, as in the stats page: progress past the furthest point reached,
  -- where a finish starts a new read-through (a re-read) counted from where it restarts.
  ev as (
    select e.id, e.user_book_id, e.format, e.percent, e.source, e.created_at,
      (e.created_at at time zone p_tz) as local_at,
      count(*) filter (where e.percent >= 100) over (
        partition by e.user_book_id order by e.created_at, e.id
        rows between unbounded preceding and 1 preceding
      ) as seg
    from public.progress_events e
    where e.user_id = p_user
  ),
  ev2 as (
    select ev.*,
      row_number() over (partition by ev.user_book_id, ev.seg order by ev.created_at, ev.id) as rn,
      max(ev.percent) over (
        partition by ev.user_book_id, ev.seg order by ev.created_at, ev.id
        rows between unbounded preceding and 1 preceding
      ) as prev_high
    from ev
  ),
  credit as (
    select ev2.*,
      case
        when ev2.rn = 1 and (ev2.seg > 0 or ev2.percent >= 100) then 0
        else greatest(0, ev2.percent - coalesce(ev2.prev_high, 0))
      end as delta,
      ev2.source in ('goodreads', 'storygraph', 'hardcover') as imported
    from ev2
  ),
  logged as (
    select c.*, s.pages, s.known_pages, s.total_seconds, s.format as copy_format
    from credit c
    join shelf s on s.id = c.user_book_id
    where not c.imported
  ),
  -- Pages read per day, at most 400 from one book in a day.
  book_days as (
    select l.user_book_id, l.local_at::date as d,
      least(400, sum(l.delta / 100 * l.pages)) as pages,
      -- What the daily ring counts: pages read, plus listening as the share of the book heard
      -- times its page count (else 300), as reading_days does.
      sum(case when l.format <> 'audiobook' and coalesce(l.known_pages, 0) <> 0 then l.delta / 100 * l.known_pages else 0 end) as ring_pages,
      sum(case when l.format = 'audiobook' then l.delta / 100 * coalesce(nullif(l.known_pages, 0), 300) else 0 end) as ring_listened,
      sum(l.delta) as ring_percent
    from logged l
    group by 1, 2
  ),
  day_pages as (
    select d, sum(pages) as pages,
      case
        when round(sum(ring_pages)) + round(sum(ring_listened)) > 0 then round(sum(ring_pages)) + round(sum(ring_listened))
        else sum(ring_percent)
      end as effort
    from book_days
    group by d
  ),
  -- Days with any logged progress (as the profile streak counts them).
  active as (
    select distinct l.local_at::date as d from logged l
  ),
  -- A fixed day keeps a streak going (On a roll), and counts for nothing else.
  streak_days as (
    select a.d from active a
    union
    select f.day from public.streak_fixes f where f.user_id = p_user
  ),
  runs as (
    select a.d, a.d - (row_number() over (order by a.d))::int as anchor from streak_days a
  ),
  gaps as (
    select a.d - lag(a.d) over (order by a.d) as gap from active a
  ),
  -- The yearly goal in its own unit (books, pages or hours), as public.reader_goal reports it.
  goals as (
    select g.year, g.target, g.done from app.reader_goals(p_user, p_tz) g
  ),
  daily_goal as (
    select coalesce((select s.daily_goal_pages from public.user_settings s where s.user_id = p_user), 20) as pages
  )
  select jsonb_build_object(
    'bookworm', (select count(*) from finished f where f.comic_kind is distinct from 'issue'),
    'page_turner', (
      select coalesce(round(sum(
        case when s.status = 'finished' then 100 else s.progress_percent end / 100 * s.pages
      )), 0)
      from shelf s
      where s.status <> 'want_to_read'
    ),
    'on_a_roll', (select coalesce(max(n), 0) from (select count(*) as n from runs group by anchor) x),
    'ring_closer', (select count(*) from day_pages, daily_goal g where round(effort) >= g.pages),
    'regular', (
      select count(*) from (
        select date_trunc('week', d) from active group by 1 having count(*) >= 5
      ) w
    ),
    'goal_getter', (select coalesce(jsonb_agg(year order by year), '[]') from goals where done >= target),
    'overachiever', (select coalesce(jsonb_agg(year order by year), '[]') from goals where done >= ceil(target * 1.5)),
    'every_which_way', (
      select count(distinct fmt) from (
        select f.format as fmt from finished f where f.format is not null
        union
        select l.format from logged l join finished f on f.id = l.user_book_id
      ) x
    ),
    'read_and_listen', (
      select count(*) from (
        select l.user_book_id from logged l
        group by 1
        having bool_or(l.format = 'audiobook') and bool_or(l.format <> 'audiobook')
      ) x
    ),
    'doorstopper', (select count(*) from finished where known_pages >= 600),
    'quick_read', (select count(*) from finished where known_pages < 150),
    'time_traveller', (select count(*) from finished where published_year < 1900),
    'series_finisher', (
      select count(*) from (
        select f.series_slug from finished f
        where f.series_slug is not null and f.series_count is not null
          and f.series_position >= 1 and f.series_position = floor(f.series_position)
        group by f.series_slug
        having count(distinct f.series_position) >= max(f.series_count)
      ) x
    ),
    'back_for_more', (select count(*) from credit c where c.seg > 0 and c.rn > 1 and c.percent >= 100),
    'critic', (select count(*) from shelf where review is not null),
    'night_owl', (select count(*) from logged where extract(hour from local_at) < 4),
    'early_bird', (select count(*) from logged where extract(hour from local_at) between 4 and 5),
    'weekend_binge', (
      select coalesce(round(max(sat.pages + coalesce(sun.pages, 0))), 0)
      from (
        select d, pages from day_pages where extract(isodow from d) = 6
        union all
        -- A Sunday without its Saturday.
        select d - 1, 0 from day_pages where extract(isodow from d) = 7
      ) sat
      left join day_pages sun on sun.d = sat.d + 1
    ),
    'comeback', (select count(*) from gaps where gap > 30),
    'know_when_to_fold', (select count(*) from shelf where status = 'did_not_finish'),
    'new_year', (select count(*) from active where extract(month from d) = 1 and extract(day from d) = 1)
  );
$function$;
