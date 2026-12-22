-- Private books, second pass, and a members-only club board (weekly audit of 2026-12-20,
-- findings 1, 2, 4 and 5; Connor said to fix them 2026-12-22).
--
-- 20270305000100_private_books_streak_fixes.sql promised that nobody else learns a private
-- book is on a reader's shelf or how far they are. Four places still told:
--
-- 1. Friend notes. Recommending a book came back "added" at once when the friend already had
--    it, and a note left at a spot was stamped "reached" as they passed it, private copy or
--    not; the sender reads both stamps. Now a private copy stamps nothing on the note, so to
--    the sender it looks exactly like a book that isn't on the shelf. The reader still gets
--    their note: the table's own rule lets them read a note once they are past its spot, and
--    they are told once (app.friend_note_reached remembers that, where no reader can look).
-- 2. public.book_quotes (friends' quotes on a book's page) showed shared quotes from a
--    private book.
-- 3. public.club_leaderboard became security definer in that migration and lost the
--    "members only" rule the table had been providing.
-- 4. public.reader_portrait listed a private book's genre and series to other viewers.

-- How far p_user is in p_book (any edition) going only by copies other people may see.
create function app.shared_position(p_user uuid, p_book uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select max(case when ub.status = 'finished' then 100 else ub.progress_percent end)
  from public.user_books ub
  join public.books b on b.id = ub.book_id
  where ub.user_id = p_user
    and not ub.private
    and (ub.book_id = p_book or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key(p_book));
$$;

revoke execute on function app.shared_position(uuid, uuid) from public, anon, authenticated;

-- Notes a reader reached in a book they keep private. Kept apart from friend_notes because
-- the sender can read that row; nobody but the database reads this one.
create table app.friend_note_reached (
  note_id uuid primary key references public.friend_notes (id) on delete cascade,
  reached_at timestamptz not null default now()
);

alter table app.friend_note_reached enable row level security;
revoke all on app.friend_note_reached from public, anon, authenticated;

-- A new note: stamped from what the sender may know (app.shared_position), nothing more.
CREATE OR REPLACE FUNCTION app.friend_notes_fill()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  new.author_id := auth.uid();
  new.created_at := now();
  new.body := nullif(btrim(coalesce(new.body, '')), '');
  new.outcome := null;
  new.reached_at := null;
  if new.kind = 'spot' and new.percent <= coalesce(app.shared_position(new.recipient_id, new.book_id), -1) then
    -- They are already past it: it is readable right away. A private copy stamps nothing.
    new.reached_at := now();
  end if;
  -- Already on their shelf (a copy others can see): nothing to "add" later.
  if new.kind = 'recommend' and app.shared_position(new.recipient_id, new.book_id) is not null then
    new.outcome := 'added';
  end if;
  -- Plenty for a friendly day; stops a flood.
  if (select count(*) from public.friend_notes
      where author_id = new.author_id and created_at > now() - interval '1 day') >= 40 then
    raise exception 'friend_note_rate_limit' using errcode = 'P0001',
      hint = 'You''ve sent a lot today. Try again tomorrow.';
  end if;
  return new;
end;
$function$;

-- Telling the recipient about a new note. Past the spot already in a private copy: the note
-- is readable now, so say so (to them only) instead of "it opens when you reach 30%".
CREATE OR REPLACE FUNCTION app.notify_friend_notes()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_title text;
  v_reached boolean;
begin
  if tg_op = 'DELETE' then
    delete from public.notifications
    where kind in ('recommendation', 'spot_note', 'spot_note_reached') and subject_id = old.id and read_at is null;
    return old;
  end if;
  begin
    select title into v_title from public.books where id = new.book_id;
    if new.kind = 'recommend' then
      perform app.notify(
        new.recipient_id, 'recommendation', new.author_id, null, new.id,
        jsonb_build_object('book_id', new.book_id, 'book_title', v_title, 'snippet', left(new.body, 140)), null
      );
    else
      v_reached := new.reached_at is not null;
      if not v_reached and new.percent <= coalesce(app.reader_position(new.recipient_id, new.book_id), -1) then
        insert into app.friend_note_reached (note_id) values (new.id) on conflict do nothing;
        v_reached := true;
      end if;
      if v_reached then
        perform app.notify(
          new.recipient_id, 'spot_note_reached', new.author_id, null, new.id,
          jsonb_build_object('book_id', new.book_id, 'book_title', v_title, 'snippet', left(new.body, 140)), null
        );
      else
        -- Never the words: only that a note is waiting, and where.
        perform app.notify(
          new.recipient_id, 'spot_note', new.author_id, null, new.id,
          jsonb_build_object('book_id', new.book_id, 'book_title', v_title, 'percent', new.percent), null
        );
      end if;
    end if;
  exception when others then
    raise warning 'friend note notification failed: %', sqlerrm;
  end;
  return new;
end;
$function$;

-- A reader's progress moved. A shared copy stamps the notes it passed and the recommendation
-- it answers, as before. A private copy stamps nothing; the reader is told once per note.
CREATE OR REPLACE FUNCTION app.friend_notes_on_progress()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_pos numeric := case when new.status = 'finished' then 100 else new.progress_percent end;
  v_key text;
  v_title text;
  n record;
begin
  if not exists (select 1 from public.friend_notes f where f.recipient_id = new.user_id
                 and ((f.kind = 'spot' and f.reached_at is null) or (f.kind = 'recommend' and f.outcome is null))) then
    return new;
  end if;
  begin
    v_key := app.book_key(new.book_id);
    select title into v_title from public.books where id = new.book_id;
    if new.private then
      for n in
        select f.id, f.author_id, f.body from public.friend_notes f
        where f.recipient_id = new.user_id and f.kind = 'spot' and f.reached_at is null and f.percent <= v_pos
          and (f.book_id = new.book_id or app.book_key(f.book_id) = v_key)
          and not exists (select 1 from app.friend_note_reached r where r.note_id = f.id)
      loop
        insert into app.friend_note_reached (note_id) values (n.id) on conflict do nothing;
        delete from public.notifications where kind = 'spot_note' and subject_id = n.id and read_at is null;
        perform app.notify(
          new.user_id, 'spot_note_reached', n.author_id, null, n.id,
          jsonb_build_object('book_id', new.book_id, 'book_title', v_title, 'snippet', left(n.body, 140)), null
        );
      end loop;
      return new;
    end if;
    for n in
      update public.friend_notes f set reached_at = now()
      where f.recipient_id = new.user_id and f.kind = 'spot' and f.reached_at is null and f.percent <= v_pos
        and (f.book_id = new.book_id or app.book_key(f.book_id) = v_key)
      returning f.id, f.author_id, f.body
    loop
      delete from public.notifications where kind = 'spot_note' and subject_id = n.id and read_at is null;
      -- Already told while the copy was private: not again.
      if not exists (select 1 from app.friend_note_reached r where r.note_id = n.id) then
        perform app.notify(
          new.user_id, 'spot_note_reached', n.author_id, null, n.id,
          jsonb_build_object('book_id', new.book_id, 'book_title', v_title, 'snippet', left(n.body, 140)), null
        );
      end if;
    end loop;
    if tg_op = 'INSERT' then
      for n in
        update public.friend_notes f set outcome = 'added'
        where f.recipient_id = new.user_id and f.kind = 'recommend' and f.outcome is null
          and (f.book_id = new.book_id or app.book_key(f.book_id) = v_key)
        returning f.id, f.author_id, f.book_id
      loop
        if app.reader_visible_to(n.author_id, new.user_id) or app.shares_buddy_read(n.author_id, new.user_id, n.book_id) then
          perform app.notify(
            n.author_id, 'recommendation_added', new.user_id, null, n.id,
            jsonb_build_object('book_id', new.book_id, 'book_title', v_title), null
          );
        end if;
      end loop;
    end if;
  exception when others then
    raise warning 'friend notes on progress failed: %', sqlerrm;
  end;
  return new;
end;
$function$;

-- Friends' quotes on a book's page: never from a copy its reader keeps private.
CREATE OR REPLACE FUNCTION public.book_quotes(p_book uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with target as (
    select app.book_key(p_book) as k
  ),
  pos as (
    select (select p.pos from app.my_book_positions() p where p.k = (select k from target)) as pos
  ),
  -- The reader, and the friends and clubmates whose shelves they can see.
  people as (
    select auth.uid() as id
    union
    select v.id from app.visible_readers() v(id)
    where app.are_friends(auth.uid(), v.id) or app.shares_club(auth.uid(), v.id)
  ),
  theirs as (
    select q.* from public.quotes q
    where auth.uid() is not null
      and q.user_id in (select id from people)
      and (q.user_id = auth.uid() or q.visibility = 'shelf')
  ),
  -- Which of the books they quoted are this book (any edition): one key per book, not per quote.
  editions as (
    select d.book_id from (select distinct t.book_id from theirs t) d
    where d.book_id = p_book or app.book_key(d.book_id) = (select k from target)
  ),
  found as (
    select t.*, t.user_id = auth.uid() as mine
    from theirs t
    where t.book_id in (select book_id from editions)
      -- A shared quote from a book its reader keeps private is theirs alone.
      and (t.user_id = auth.uid() or not app.keeps_private(t.user_id, t.book_id))
  ),
  shown as (
    select f.* from found f, pos where f.mine or f.percent <= coalesce(pos.pos, 100)
  ),
  locked as (
    select f.percent from found f, pos where not f.mine and f.percent > coalesce(pos.pos, 100)
  )
  select jsonb_build_object(
    'viewer', case when (select pos from pos) is null then 'not_started' else 'reading' end,
    'locked_count', (select count(*) from locked),
    'next_locked_percent', (select min(percent) from locked),
    'quotes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id,
        'user_id', o.user_id,
        'username', p.username,
        'display_name', p.display_name,
        'avatar_url', p.avatar_url,
        'book_id', o.book_id,
        'body', o.body,
        'note', o.note,
        'percent', o.percent,
        'place_label', o.place_label,
        'visibility', o.visibility,
        'pinned', o.pinned_at is not null,
        'source', o.source,
        'created_at', o.created_at,
        'mine', o.mine,
        'covered', not o.mine and (select pos from pos) is null
      ) order by o.mine desc, o.percent nulls last, o.created_at)
      from (select * from shown order by mine desc, percent nulls last, created_at limit 200) o
      join public.profiles p on p.id = o.user_id
    ), '[]'::jsonb)
  );
$function$;

-- A club's board, for its members.
CREATE OR REPLACE FUNCTION public.club_leaderboard(p_club uuid, p_tz text DEFAULT 'UTC'::text)
 RETURNS TABLE(user_id uuid, days_this_week integer, books_this_year integer, streak integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with members as (
    select m.user_id from public.club_memberships m
    where m.club_id = p_club
      -- Members only: the function reads past the table's own rule, so it asks.
      and app.is_club_member(p_club)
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

-- A reader's portrait: other viewers don't get the genre or series of a private book.
CREATE OR REPLACE FUNCTION public.reader_portrait(p_user uuid, p_tz text DEFAULT 'UTC'::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with me as (
    select
      -- The reader's own zone when the app has it (a friend's night is their night), else the viewer's.
      coalesce(
        (select s.time_zone from public.user_settings s where s.user_id = p_user and app.is_time_zone(s.time_zone)),
        app.valid_tz(p_tz)
      ) as tz,
      not coalesce((select s.bookcase_show_dates from public.user_settings s where s.user_id = p_user), true) as hides_dates,
      p_user = (select auth.uid()) as mine
  ),
  -- Finished books; single comic issues aren't books (app.counts_as_book).
  finished as (
    select
      ub.format,
      ub.started_on,
      ub.finished_on,
      coalesce(ub.total_pages, b.page_count) as pages,
      b.comic_kind,
      coalesce(ub.own_genre, b.subjects[1], case when b.comic_kind is not null then 'graphic-novels' end) as genre,
      -- own_series_name: null = the catalog's series, '' = "not in a series".
      case
        when ub.own_series_name = '' then null
        else nullif(lower(btrim(coalesce(ub.own_series_name, b.series_name))), '')
      end as series,
      coalesce(ub.own_series_position, b.series_position) as series_position,
      case when ub.own_series_name is null then b.series_count end as series_count,
      ub.private
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = p_user
      and ub.status = 'finished'
      and b.comic_kind is distinct from 'issue'
  ),
  -- Genres and series say what kind of book it was, so a private book is in them for its
  -- reader only. The plain counts (books, formats, length, pace) still include it.
  named as (
    select f.* from finished f, me m where m.mine or not f.private
  ),
  genres as (
    select f.genre as slug, count(*)::int as books
    from named f
    where f.genre is not null
    group by f.genre
    order by count(*) desc, f.genre
    limit 3
  ),
  series as (
    select
      f.series,
      count(*)::int as books,
      -- Read start to finish: every numbered book of a series whose length the catalog knows.
      coalesce(
        max(f.series_count) is not null
          and count(distinct f.series_position) filter (
            where f.series_position >= 1 and f.series_position = floor(f.series_position)
          ) >= max(f.series_count),
        false
      ) as complete
    from named f
    where f.series is not null
    group by f.series
  ),
  -- Days from the first page to the last, for books with both dates that make sense.
  spans as (
    select (f.finished_on - f.started_on + 1) as days
    from finished f
    where f.started_on is not null
      and f.finished_on >= f.started_on
      and f.finished_on - f.started_on <= 365
  ),
  -- Each part of each day the reader logged progress in, over the last year.
  logged as (
    select distinct
      l.local_at::date as day,
      case
        when extract(hour from l.local_at) between 5 and 11 then 'morning'
        when extract(hour from l.local_at) between 12 and 16 then 'afternoon'
        when extract(hour from l.local_at) between 17 and 21 then 'evening'
        else 'night'
      end as part
    from (
      select e.created_at at time zone m.tz as local_at
      from public.progress_events e, me m
      where e.user_id = p_user
        and e.source not in ('goodreads', 'storygraph', 'hardcover')
        and e.created_at > now() - interval '365 days'
    ) l
  )
  select case when app.can_see_reader(p_user) then
    jsonb_build_object(
      'books', (select count(*)::int from finished),
      'genres', coalesce((select jsonb_agg(jsonb_build_object('slug', g.slug, 'books', g.books) order by g.books desc, g.slug) from genres g), '[]'::jsonb),
      'genre_books', (select count(*)::int from named f where f.genre is not null),
      'formats', (
        select jsonb_build_object(
          'physical', count(*) filter (where f.format = 'physical')::int,
          'ebook', count(*) filter (where f.format = 'ebook')::int,
          'audiobook', count(*) filter (where f.format = 'audiobook')::int
        )
        from finished f
      ),
      'length', (
        select case when count(*) > 0 then
          jsonb_build_object('median_pages', round(percentile_cont(0.5) within group (order by f.pages))::int, 'books', count(*)::int)
        end
        from finished f
        where f.pages > 0 and f.comic_kind is null
      ),
      'series', (
        select jsonb_build_object(
          'started', count(*)::int,
          'continued', count(*) filter (where s.books >= 2)::int,
          'completed', count(*) filter (where s.complete)::int,
          'books', coalesce(sum(s.books), 0)::int
        )
        from series s
      ),
      'pace', (
        select case when m.hides_dates and not m.mine then null else
          jsonb_build_object(
            'median_days', (select round(percentile_cont(0.5) within group (order by sp.days))::int from spans sp),
            'dated_books', (select count(*)::int from spans),
            'last_year', (select count(*)::int from finished f where f.finished_on > (now() at time zone m.tz)::date - 365)
          )
        end
        from me m
      ),
      'hours', (
        select case when m.hides_dates and not m.mine then null else
          (
            select jsonb_build_object(
              'morning', count(*) filter (where l.part = 'morning')::int,
              'afternoon', count(*) filter (where l.part = 'afternoon')::int,
              'evening', count(*) filter (where l.part = 'evening')::int,
              'night', count(*) filter (where l.part = 'night')::int,
              'days', count(distinct l.day)::int,
              'weekend_days', count(distinct l.day) filter (where extract(isodow from l.day) >= 6)::int
            )
            from logged l
          )
        end
        from me m
      ),
      -- For the owner: others don't get pace and time of day.
      'dates_hidden', (select m.hides_dates and m.mine from me m)
    )
  end;
$function$;
