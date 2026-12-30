-- Shared shelves, Activity and a book's readers stay quick with a big library, and a friend's
-- review of another edition can be cheered and answered.
--
-- 1. The key that matches two editions of one book (app.book_key) was worked out again for
--    every book of the caller's, for every book or card shown: a shelf of 120 books opened by
--    a reader of 600 took five seconds. Each function below works it out once.
-- 2. book_reviews found only copies of the very entry that is open, while the page lists
--    everybody with any edition (book_people): their stars showed with nothing to cheer.
--
-- The same functions as before with the same arguments and answers; who may see what is unchanged.

/**
 * A shelf as its page and Activity show it: name, owner, the books in the owner's order (the
 * first p_limit of them, or all), each with its note and the caller's own place in the same
 * book. Checks nothing: callers decide who may ask (app.shelf_role). A private copy is on
 * it for its reader alone. p_people is false for somebody who only has the link: then no
 * "suggested by" and nothing of where a copy came from.
 */
create or replace function app.shelf_json(p_shelf uuid, p_limit int, p_people boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with shelf as (
    select c.* from public.collections c where c.id = p_shelf
  ),
  entries as materialized (
    select cb.user_book_id, cb.note, cb.suggested_by, ub.book_id,
      -- Once a book, and only where it is needed: to find the caller's own copies.
      case when auth.uid() <> s.user_id then app.book_key(ub.book_id) end as key,
      row_number() over (order by cb.position, cb.added_at desc, cb.user_book_id) as n
    from shelf s
    join public.collection_books cb on cb.collection_id = s.id
    join public.user_books ub on ub.id = cb.user_book_id
    where not ub.private or s.user_id = auth.uid()
  ),
  -- The caller's own copies, to mark each book on somebody else's shelf.
  mine as materialized (
    select ub.id, ub.book_id, ub.status, ub.progress_percent,
      app.book_match_key(b.open_library_id, b.title, b.authors) as key
    from shelf s
    join public.user_books ub on ub.user_id = auth.uid() and ub.user_id <> s.user_id
    join public.books b on b.id = ub.book_id
  ),
  marked as (
    select e.*, m.id as my_copy, m.status as my_status, m.progress_percent as my_percent
    from entries e
    left join lateral (
      select m.id, m.status, m.progress_percent
      from mine m
      where m.book_id = e.book_id or m.key = e.key
      order by case m.status when 'finished' then 0 when 'reading' then 1 when 'want_to_read' then 2 else 3 end
      limit 1
    ) m on true
  )
  select jsonb_build_object(
    'id', s.id,
    'name', s.name,
    'description', s.description,
    'numbered', s.numbered,
    'visibility', s.visibility,
    'shared_at', s.shared_at,
    'owner', app.shelf_person(s.user_id),
    'count', (select count(*) from marked),
    -- Yours to tick off: how many you've read, and how many aren't in your library at all.
    'my_read', case when auth.uid() is not null and auth.uid() <> s.user_id
      then (select count(*) from marked k where k.my_status = 'finished') end,
    'missing', case when auth.uid() is not null and auth.uid() <> s.user_id
      then (select count(*) from marked k where k.my_copy is null) end,
    'books', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          -- The owner's copy: what a note or a new order is saved against.
          'entry_id', case when s.user_id = auth.uid() then k.user_book_id end,
          'book', (
            -- The cover its owner chose for it, as the shelf shows in their library.
            select jsonb_build_object('id', b.id, 'title', b.title, 'authors', to_jsonb(b.authors), 'cover_url', public.cover_for(b.id, s.user_id))
            from public.books b where b.id = k.book_id
          ),
          'note', k.note,
          'suggested_by', case when p_people and k.suggested_by is not null then app.shelf_person(k.suggested_by) end,
          'mine', case when k.my_copy is not null
            then jsonb_build_object('status', k.my_status, 'percent', floor(k.my_percent)::int) end
        ) order by k.n
      )
      from marked k
      where p_limit is null or k.n <= p_limit
    ), '[]'::jsonb),
    -- A copy says whose shelf it was made from, and which while that one can still be opened.
    'copied_from', case when p_people and (s.copied_from is not null or s.copied_from_user is not null) then
      jsonb_build_object(
        'owner', app.shelf_person(coalesce((select o.user_id from public.collections o where o.id = s.copied_from), s.copied_from_user)),
        'shelf', (
          select jsonb_build_object('id', o.id, 'name', o.name)
          from public.collections o
          where o.id = s.copied_from and app.shelf_role(o) is not null
        )
      )
    end
  )
  from shelf s;
$$;

/**
 * "Save a copy": a shelf of the caller's own with the same name, description, numbering and
 * books in the same order. The books they don't have go on their Want to read first, since a
 * shelf holds its reader's own copies. The notes stay behind: they are the owner's words.
 * The copy remembers where it came from and never changes with the original. Runs as the
 * caller; app.collections_sharing lets copied_from through for this one insert.
 */
create or replace function public.save_shelf_copy(p_shelf uuid)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_page jsonb;
  v_name text;
  v_try text;
  v_n int := 1;
  v_new uuid;
begin
  v_page := public.shelf_page(p_shelf);
  if auth.uid() is null or v_page is null or v_page ->> 'viewer' = 'owner' then
    raise exception 'shelf not found' using errcode = '42501';
  end if;
  perform public.add_shelf_to_list(p_shelf);

  -- A shelf's name is yours once: "Cozy fantasy", then "Cozy fantasy (copy)", "(copy 2)"...
  v_name := btrim(v_page ->> 'name');
  v_try := v_name;
  while exists (select 1 from public.collections c where c.user_id = auth.uid() and lower(btrim(c.name)) = lower(v_try)) loop
    v_try := btrim(left(v_name, 60 - 9)) || case when v_n = 1 then ' (copy)' else ' (copy ' || v_n || ')' end;
    v_n := v_n + 1;
    if v_n > 30 then
      raise exception 'shelf_copy_name' using errcode = 'P0001', hint = 'Rename one of your copies of this shelf first.';
    end if;
  end loop;

  perform set_config('app.shelf_copy', p_shelf::text, true);
  insert into public.collections (name, description, numbered, copied_from, copied_from_user)
  values (v_try, v_page ->> 'description', coalesce((v_page ->> 'numbered')::boolean, false), p_shelf, (v_page -> 'owner' ->> 'id')::uuid)
  returning id into v_new;
  perform set_config('app.shelf_copy', '', true);

  -- The caller's own copy of each book (any edition), in the shelf's order.
  insert into public.collection_books (collection_id, user_book_id, position)
  with theirs as materialized (
    select x.book_id, app.book_key(x.book_id) as key, x.n
    from (
      select (t.entry -> 'book' ->> 'id')::uuid as book_id, t.n
      from jsonb_array_elements(v_page -> 'books') with ordinality as t(entry, n)
    ) x
  ),
  own as materialized (
    select ub.id, ub.book_id, app.book_match_key(b.open_library_id, b.title, b.authors) as key
    from public.user_books ub join public.books b on b.id = ub.book_id
    where ub.user_id = auth.uid()
  )
  select v_new, mine.id, min(t.n)
  from theirs t
  join lateral (
    select o.id
    from own o
    where o.book_id = t.book_id or o.key = t.key
    order by (o.book_id = t.book_id) desc
    limit 1
  ) mine on true
  group by mine.id;
  return v_new;
end;
$$;

/**
 * A finished, rated or reviewed copy as a card: who, which book (wearing their cover), what
 * they thought, the cheers on it, how many answered and the newest answer, and how far the
 * caller is in the same book when they are still reading it with the spoiler shield on.
 * Runs with the caller's rights.
 */
create or replace function app.review_card(c public.user_books)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with mine as (
    -- The caller's own place in this book (any edition), while they read it with the shield on.
    select max(ub.progress_percent) as percent,
      coalesce(bool_or(ub.status = 'finished'), false) as finished
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = auth.uid() and c.user_id <> auth.uid()
      and (ub.status = 'finished' or (ub.status = 'reading' and ub.spoiler_shield))
      and (ub.book_id = c.book_id or app.book_match_key(b.open_library_id, b.title, b.authors) = (select app.book_key(c.book_id)))
  ),
  guard as (
    -- A buddy's review waits until you finish too (as book_people does).
    select c.user_id <> auth.uid() and not m.finished and app.shares_buddy_read(auth.uid(), c.user_id, c.book_id) as waits,
      case when m.finished then null else m.percent end as my_percent
    from mine m
  )
  select jsonb_build_object(
    'id', c.id,
    'user', (
      select jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url)
      from public.profiles p where p.id = c.user_id
    ),
    'book', (
      select jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', public.cover_for(b.id, c.user_id))
      from public.books b where b.id = c.book_id
    ),
    'status', c.status,
    'rating', case when g.waits then null else c.rating end,
    'review', case when g.waits then null else c.review end,
    'review_has_spoilers', c.review_has_spoilers,
    'moods', case when g.waits then '[]'::jsonb else to_jsonb(c.moods) end,
    'pace', case when g.waits then null else c.pace end,
    'finished_on', c.finished_on,
    'at', app.review_time(c),
    'waits', g.waits,
    'my_percent', g.my_percent,
    'cheers', coalesce((
      select jsonb_agg(jsonb_build_object('emoji', x.emoji, 'from_user', x.from_user))
      from (
        select distinct ch.emoji, ch.from_user
        from public.cheers ch
        where ch.user_book_id = c.id
           or ch.progress_event_id in (select e.id from public.progress_events e where e.user_book_id = c.id and e.percent >= 100)
      ) x
    ), '[]'::jsonb),
    'reply_count', (select count(*) from public.review_replies r where r.user_book_id = c.id),
    'last_reply', case when g.waits then null else (
      select jsonb_build_object('author_id', r.author_id, 'author_name', p.display_name, 'body', r.body, 'created_at', r.created_at)
      from public.review_replies r join public.profiles p on p.id = r.author_id
      where r.user_book_id = c.id
      order by r.created_at desc limit 1
    ) end
  )
  from guard g;
$$;

/**
 * What readers you can see made of one book, in any edition: a card for everyone who finished,
 * rated or reviewed it, yours included, newest first. One card for each reader, of the copy
 * they wrote or gave stars in, else the one they got furthest with (as book_people picks). The
 * book's page adds the cheers and answers from these.
 */
create or replace function public.book_reviews(p_book uuid, p_limit int default 30)
returns setof jsonb
language sql
stable
set search_path = ''
as $$
  with target as (
    select app.book_key(p_book) as k
  ),
  copies as (
    select c as copy
    from public.user_books c
    where c.book_id = p_book and app.is_answerable(c)
    union all
    -- Another edition: yours, your friends' and your clubmates', the people the page lists.
    select c as copy
    from public.user_books c
    join public.books b on b.id = c.book_id
    where (c.user_id = (select auth.uid()) or c.user_id in (select app.my_people()))
      and c.book_id <> p_book
      and app.is_answerable(c)
      and app.book_match_key(b.open_library_id, b.title, b.authors) = (select t.k from target t)
  ),
  readers as (
    select distinct on ((s.copy).user_id) s.copy
    from copies s
    order by (s.copy).user_id, (s.copy).review is not null desc, (s.copy).rating is not null desc,
      (s.copy).status = 'finished' desc, (s.copy).progress_percent desc, (s.copy).updated_at desc
  )
  select app.review_card(r.copy)
  from readers r
  order by coalesce(app.review_time(r.copy), (r.copy).updated_at) desc
  limit least(greatest(p_limit, 1), 100);
$$;

/**
 * You, your friends and your club mates on one book, whatever edition: who finished it, in how
 * many days (ties share a place), then who is reading it now and which day they're on.
 */
create or replace function public.finish_times(p_book uuid)
returns table (
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  format public.reading_format,
  place int,
  days int,
  day int,
  progress_percent numeric
)
language sql
stable
security definer
set search_path = ''
as $$
  with copies as (
    select ub.* from public.user_books ub where ub.user_id = (select auth.uid())
    union all
    select ub.* from app.shared_copies() ub
  ),
  same as (
    select c.*, app.finish_days(c.id) as days
    from copies c
    join public.books b on b.id = c.book_id
    where (c.book_id = p_book or app.book_match_key(b.open_library_id, b.title, b.authors) = (select app.book_key(p_book)))
      and app.shows_dates(c.user_id)
  ),
  people as (
    select distinct on (s.user_id) s.user_id, s.format, s.days, s.progress_percent,
      app.reader_day(s.user_id, now()) - s.started_on + 1 as day
    from same s
    where s.days is not null
       -- Someone who put it down months ago isn't on day 200.
       or (s.status = 'reading' and s.progress_percent > 0 and s.started_on is not null and s.last_active_at > now() - interval '14 days')
    order by s.user_id, s.days is null, s.finished_on desc
  )
  select p.user_id, pr.username, pr.display_name, pr.avatar_url, p.format,
    case when p.days is not null then (rank() over (order by p.days nulls last))::int end,
    p.days,
    case when p.days is null then greatest(p.day, 1) end,
    case when p.days is null then p.progress_percent end
  from people p
  join public.profiles pr on pr.id = p.user_id
  order by p.days nulls last, p.progress_percent desc, pr.display_name
  limit 60;
$$;

/** The same for a club's read, once the club has met about it (or moved it to its past reads). */
create or replace function public.club_finish_times(p_club_book uuid)
returns table (
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  format public.reading_format,
  place int,
  days int
)
language sql
stable
security definer
set search_path = ''
as $$
  with read as materialized (
    select cb.*, app.book_key(cb.book_id) as key from public.club_books cb
    where cb.id = p_club_book and app.is_club_member(cb.club_id)
      and (cb.status = 'finished' or exists (
        select 1 from public.meetings m
        where m.club_book_id = cb.id and coalesce(m.ends_at, m.starts_at + interval '2 hours') < now()
      ))
  ),
  copies as (
    select ub.* from public.user_books ub where ub.user_id = (select auth.uid())
    union all
    select ub.* from app.shared_copies() ub
  ),
  people as (
    select distinct on (ub.user_id) ub.user_id, ub.format, app.finish_days(ub.id) as days
    from read r
    join public.club_memberships m on m.club_id = r.club_id
    join copies ub on ub.user_id = m.user_id
    join public.books b on b.id = ub.book_id
    where (ub.book_id = r.book_id or app.book_match_key(b.open_library_id, b.title, b.authors) = r.key)
      and app.shows_dates(ub.user_id)
      -- Read with the club, not years before it picked the book.
      and ub.finished_on >= (r.created_at at time zone 'utc')::date - 1
      and app.finish_days(ub.id) is not null
    order by ub.user_id, ub.finished_on desc
  )
  select p.user_id, pr.username, pr.display_name, pr.avatar_url, p.format,
    (rank() over (order by p.days))::int, p.days
  from people p
  join public.profiles pr on pr.id = p.user_id
  order by p.days, pr.display_name;
$$;
