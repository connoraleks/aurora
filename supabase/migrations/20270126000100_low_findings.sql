-- Security scan 2026-12-15, the low findings (F18 F19 F23 F30 F33-F35 F37-F42) plus the
-- groundwork for F14 (who added a book).

-- ---------------------------------------------------------------------------
-- F18: deleting a meeting only clears that meeting's own unread notifications
-- ---------------------------------------------------------------------------
-- The cleanup matched any notification whose subject_id equalled the meeting's id, whatever
-- its kind or club. Readers could choose a meeting's id, so deleting a meeting could wipe
-- other people's unread notifications about something else.

create or replace function app.notify_meetings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member record;
  v_kind text;
  v_row public.meetings;
begin
  if tg_op = 'INSERT' then
    v_kind := 'meeting_new';
    v_row := new;
  elsif tg_op = 'UPDATE' then
    if (new.starts_at, new.location, new.video_url) is not distinct from (old.starts_at, old.location, old.video_url) then
      return null;
    end if;
    v_kind := 'meeting_changed';
    v_row := new;
    -- A moved meeting gets a fresh reminder.
    if new.starts_at is distinct from old.starts_at then
      update public.meetings set reminded_at = null where id = new.id and reminded_at is not null;
    end if;
  else
    -- Past meetings vanish quietly.
    if old.starts_at < now() then
      return null;
    end if;
    v_kind := 'meeting_cancelled';
    v_row := old;
    -- Earlier notifications about it would lead nowhere. Only this meeting's own.
    delete from public.notifications
    where subject_id = old.id
      and club_id = old.club_id
      and kind in ('meeting_new', 'meeting_changed', 'meeting_reminder')
      and read_at is null;
  end if;

  for v_member in select m.user_id from public.club_memberships m where m.club_id = v_row.club_id loop
    perform app.notify(
      v_member.user_id, v_kind, coalesce(auth.uid(), v_row.created_by), v_row.club_id,
      case when v_kind = 'meeting_cancelled' then null else v_row.id end,
      app.meeting_data(v_row)
    );
  end loop;
  return null;
end;
$$;

-- Readers don't choose ids for the rows they create. (Neither app sends one.)
create function app.server_chosen_id()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated' then
    if tg_op = 'INSERT' then
      new.id := gen_random_uuid();
    else
      new.id := old.id;
    end if;
  end if;
  return new;
end;
$$;

create trigger meetings_server_id before insert or update of id on public.meetings
  for each row execute function app.server_chosen_id();

-- ---------------------------------------------------------------------------
-- F19: confirming an import match can only put plain author names on a book
-- ---------------------------------------------------------------------------
-- The names come from the reader's own import file, so they are capped (8 names of up to
-- 100 characters, letters and the usual name punctuation) before they reach the shared book.

create or replace function public.confirm_import_match(p_entry uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_book uuid;
  v_original jsonb;
  v_title text;
  v_authors text[];
begin
  select book_id, import_original into v_book, v_original
  from public.user_books where id = p_entry and user_id = auth.uid();
  if v_book is null then
    raise exception 'not your book' using errcode = '42501';
  end if;

  if v_original is not null then
    v_title := nullif(btrim(v_original ->> 'title'), '');
    select coalesce(array_agg(btrim(a)) filter (where btrim(a) <> ''), '{}')
      into v_authors
    from (
      select a from jsonb_array_elements_text(
        case when jsonb_typeof(v_original -> 'authors') = 'array' then v_original -> 'authors' else '[]'::jsonb end
      ) a
      limit 8
    ) x;

    update public.books b set
      title = case when v_title is not null and lower(b.title) = lower(v_title) then v_title else b.title end,
      authors = case
        when cardinality(v_authors) > 0
          and exists (select 1 from unnest(v_authors) x where x ~ '[A-Za-z]')
          and not exists (
            select 1 from unnest(v_authors) x
            where char_length(x) > 100 or x !~ '^[[:alpha:]][[:alpha:][:space:].,''’-]*$'
          )
          and not exists (select 1 from unnest(b.authors) y where y ~ '[A-Za-z]')
        then v_authors else b.authors end
    where b.id = v_book;
  end if;

  update public.user_books set needs_check = false, import_original = null where id = p_entry;
end;
$$;

-- ---------------------------------------------------------------------------
-- F30: reports carry the time they were made, and a reader files at most 20 a day
-- ---------------------------------------------------------------------------

create function app.reports_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.created_at := now();
  if new.reporter_id is not null and (
    select count(*) from public.reports r
    where r.reporter_id = new.reporter_id and r.created_at > now() - interval '1 day'
  ) >= 20 then
    raise exception 'you have sent a lot of reports today; try again tomorrow' using errcode = '54000';
  end if;
  return new;
end;
$$;

-- Runs after reports_fill (triggers fire in name order), so reporter_id is already set.
create trigger reports_limit before insert on public.reports
  for each row execute function app.reports_limit();

create index if not exists reports_reporter_created_idx on public.reports (reporter_id, created_at);

-- ---------------------------------------------------------------------------
-- Blocks, one way at a time (F35, F41)
-- ---------------------------------------------------------------------------
-- What a block hides from the viewer: anything by someone they blocked, and anything by
-- someone who blocked them, except from that club's admins, who still need to see (and
-- hide) it. Otherwise a member could block the admins and post what they can't moderate.

create function app.hidden_by_block(p_author uuid, p_club uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_author is not null and p_author <> auth.uid() and (
    exists (select 1 from public.blocks where blocker_id = auth.uid() and blocked_id = p_author)
    or (
      exists (select 1 from public.blocks where blocker_id = p_author and blocked_id = auth.uid())
      and not app.is_club_admin(p_club)
    )
  );
$$;
revoke execute on function app.hidden_by_block(uuid, uuid) from public, anon;
grant execute on function app.hidden_by_block(uuid, uuid) to authenticated;

drop policy comments_select on public.comments;
create policy comments_select on public.comments for select to authenticated
  using (
    app.is_club_member(club_id)
    and (
      author_id = auth.uid()
      or (
        anchor_percent <= app.viewer_position(book_id)
        and not app.hidden_by_block(author_id, club_id)
        and (hidden_at is null or app.is_club_admin(club_id))
      )
    )
  );

drop policy polls_select on public.polls;
create policy polls_select on public.polls for select to authenticated
  using (app.is_club_member(club_id) and not app.hidden_by_block(created_by, club_id));

-- An option shows with its poll.
drop policy poll_options_select on public.poll_options;
create policy poll_options_select on public.poll_options for select to authenticated
  using (poll_id in (select p.id from public.polls p));

drop policy nominations_select on public.round_nominations;
create policy nominations_select on public.round_nominations for select to authenticated
  using (
    app.is_club_member(app.round_club(round_id))
    and not app.hidden_by_block(nominated_by, app.round_club(round_id))
  );

-- ---------------------------------------------------------------------------
-- F33: club quests only count members whose reading every clubmate may see
-- ---------------------------------------------------------------------------
-- Left out: shelves shared with friends only (or nobody), and anyone in a block with
-- another member of the club.

create or replace function app.quest_members(p_club uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id from public.club_memberships m
  where m.club_id = p_club
    and app.shelf_visibility(m.user_id) in ('everyone', 'friends_and_clubs')
    and not exists (
      select 1 from public.club_memberships o
      where o.club_id = p_club and o.user_id <> m.user_id
        and app.is_blocked_pair(m.user_id, o.user_id)
    );
$$;

-- ---------------------------------------------------------------------------
-- F34: a duel's time zones stay out of what the other side can read
-- ---------------------------------------------------------------------------
-- Every reader-facing function that needs them is security definer and keeps reading them.

revoke select on public.duels from authenticated;
grant select (
  id, challenger_id, opponent_id, metric, book_id, length_days, status, created_at,
  starts_at, ends_at, finished_at, challenger_score, opponent_score, winner_id
) on public.duels to authenticated;

-- ---------------------------------------------------------------------------
-- F23: the covers bucket takes cover photos for books on your shelf, 50 at most
-- ---------------------------------------------------------------------------

-- <your id>/<book id>-<milliseconds>.jpg, for a book on your shelf (the shape both apps use).
create function app.is_cover_upload_name(p_name text, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user is not null
    and p_name ~ ('^' || p_user::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9]{10,16}\.jpg$')
    and exists (
      select 1 from public.user_books ub
      where ub.user_id = p_user and ub.book_id = substring(p_name from 38 for 36)::uuid
    );
$$;
revoke execute on function app.is_cover_upload_name(text, uuid) from public, anon;
grant execute on function app.is_cover_upload_name(text, uuid) to authenticated;

-- Skipped where there's no storage schema (the plain-Postgres test shim).
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    execute $f$
      create function app.cover_upload_count(p_user uuid)
      returns int
      language sql
      stable
      security definer
      set search_path = ''
      as $body$
        select count(*)::int from storage.objects o
        where o.bucket_id = 'covers' and o.name like p_user::text || '/%';
      $body$
    $f$;
    revoke execute on function app.cover_upload_count(uuid) from public, anon;
    grant execute on function app.cover_upload_count(uuid) to authenticated;

    drop policy if exists covers_insert_own on storage.objects;
    execute $p$
      create policy covers_insert_own on storage.objects for insert to authenticated
        with check (
          bucket_id = 'covers'
          and app.is_cover_upload_name(name, (select auth.uid()))
          and app.cover_upload_count((select auth.uid())) < 50
        )
    $p$;
    drop policy if exists covers_update_own on storage.objects;
    execute $p$
      create policy covers_update_own on storage.objects for update to authenticated
        using (bucket_id = 'covers' and (storage.foldername(name))[1] = (select auth.uid())::text)
        with check (bucket_id = 'covers' and app.is_cover_upload_name(name, (select auth.uid())))
    $p$;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- F37: the shared "Picked for you" budget goes to settled readers first
-- ---------------------------------------------------------------------------
-- Accounts under 3 days old get no picks; accounts under 30 days old stop once the day's
-- shared calls reach 35 of 50, leaving the rest for long-standing readers.

create or replace function public.claim_reader_picks(p_user uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.reader_picks;
  v_joined timestamptz;
begin
  -- Switched off by the reader: never.
  if exists (select 1 from public.user_settings s where s.user_id = p_user and not s.weekly_picks) then
    return false;
  end if;
  select p.created_at into v_joined from public.profiles p where p.id = p_user;
  if v_joined is null or v_joined > now() - interval '3 days' then
    return false;
  end if;

  insert into public.reader_picks (user_id) values (p_user) on conflict (user_id) do nothing;
  select * into r from public.reader_picks where user_id = p_user for update;

  -- One try a day per reader, whether or not it worked.
  if r.tried_at is not null and r.tried_at > now() - interval '1 day' then
    return false;
  end if;
  -- A fresh list weekly, or sooner once they've finished another book.
  if r.made_at is not null and r.made_at > now() - interval '7 days' and not exists (
    select 1 from public.user_books ub
    where ub.user_id = p_user and ub.status = 'finished' and ub.updated_at > r.made_at
  ) then
    return false;
  end if;

  -- Hard caps for everyone together: 400 calls a month, 50 a day (35 for newer accounts).
  perform pg_advisory_xact_lock(hashtext('public.picks_usage'));
  if (select coalesce(sum(calls), 0) from public.picks_usage
      where day >= date_trunc('month', current_date)::date) >= 400 then
    return false;
  end if;
  insert into public.picks_usage as u (day, calls) values (current_date, 1)
    on conflict (day) do update set calls = u.calls + 1
    where u.calls < case when v_joined > now() - interval '30 days' then 35 else 50 end;
  if not found then
    return false;
  end if;

  update public.reader_picks set tried_at = now() where user_id = p_user;
  return true;
end;
$$;

-- ---------------------------------------------------------------------------
-- F38: what readers think of a book needs three other readers who share their shelf
-- ---------------------------------------------------------------------------
-- The caller, accounts under a week old and private shelves no longer count, and moods and
-- pace need three readers like the rating does. So a few extra accounts can't single out
-- one hidden reader's rating, moods or pace.

create or replace function public.book_reader_stats(p_book uuid)
returns table (
  ratings_count int,
  average_rating numeric,
  readers int,
  moods text[],
  pace text
)
language sql
stable
security definer
set search_path = ''
as $$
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
$$;

-- ---------------------------------------------------------------------------
-- F39: competition achievements only compare against readers you may see
-- ---------------------------------------------------------------------------

-- can_see_reader(), for a given viewer instead of the signed-in one.
create function app.reader_visible_to(p_viewer uuid, p_reader uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_reader = p_viewer
    or (
      p_viewer is not null
      and not app.is_blocked_pair(p_viewer, p_reader)
      and case app.shelf_visibility(p_reader)
        when 'everyone' then true
        when 'friends_and_clubs' then app.are_friends(p_viewer, p_reader) or app.shares_club(p_viewer, p_reader)
        when 'friends' then app.are_friends(p_viewer, p_reader)
        else false
      end
    );
$$;
revoke execute on function app.reader_visible_to(uuid, uuid) from public, anon, authenticated;

create or replace function app.competition_achievement_values(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with losses as (
    select d.finished_at, row_number() over (order by d.finished_at, d.id) as n
    from public.duels d
    where d.status = 'finished' and d.winner_id is not null and d.winner_id <> p_user
      and p_user in (d.challenger_id, d.opponent_id)
  )
  select jsonb_build_object(
    -- Furthest along in a club read when its meeting started (the first to get there, if
    -- several had finished), with at least one other member reading. Only members whose
    -- reading p_user may see take part.
    'pace_setter', (
      select count(*)
      from public.meetings m
      join public.club_books cb on cb.id = m.club_book_id
      join public.club_memberships me on me.club_id = m.club_id and me.user_id = p_user
      cross join lateral (
        select s.user_id, count(*) over () as readers
        from (
          select e.user_id, max(e.percent) as top
          from public.progress_events e
          join public.club_memberships cm on cm.club_id = m.club_id and cm.user_id = e.user_id
          where e.book_id = cb.book_id and e.created_at <= m.starts_at
            and app.is_live_log(e.source, e.created_at, e.recorded_at)
            and app.reader_visible_to(p_user, e.user_id)
          group by e.user_id
        ) s
        cross join lateral (
          select min(e2.created_at) as reached
          from public.progress_events e2
          where e2.user_id = s.user_id and e2.book_id = cb.book_id and e2.percent >= s.top
            and e2.created_at <= m.starts_at
            and app.is_live_log(e2.source, e2.created_at, e2.recorded_at)
        ) r
        where s.top > 0
        order by s.top desc, r.reached, s.user_id
        limit 1
      ) lead
      where m.starts_at <= now() and lead.user_id = p_user and lead.readers >= 2
    ),
    -- Finished a club read within an hour of another member (one p_user may see).
    'photo_finish', (
      select count(distinct cb.id)
      from public.club_books cb
      join public.club_memberships me on me.club_id = cb.club_id and me.user_id = p_user
      join public.progress_events mine
        on mine.user_id = p_user and mine.book_id = cb.book_id and mine.percent >= 100
        and app.is_live_log(mine.source, mine.created_at, mine.recorded_at)
      join public.progress_events theirs
        on theirs.book_id = cb.book_id and theirs.user_id <> p_user and theirs.percent >= 100
        and theirs.created_at between mine.created_at - interval '1 hour' and mine.created_at + interval '1 hour'
        and app.is_live_log(theirs.source, theirs.created_at, theirs.recorded_at)
      join public.club_memberships cm on cm.club_id = cb.club_id and cm.user_id = theirs.user_id
      where app.reader_visible_to(p_user, theirs.user_id)
    ),
    -- Weeks you topped your league, with someone to beat and something read.
    'league_champion', (
      select count(*) from public.league_results r
      where r.user_id = p_user and r.rank = 1 and r.points > 0 and r.participants >= 2
    ),
    'duelist', (select count(*) from public.duels d where d.status = 'finished' and d.winner_id = p_user),
    -- Five duels lost, and a new challenge sent after the fifth.
    'good_sport', (
      select least((select count(*) from losses), 4)
        + case
            when exists (
              select 1 from losses l
              join public.duels c on c.challenger_id = p_user and c.created_at > l.finished_at
              where l.n = 5
            ) then 1
            else 0
          end
    ),
    'quest_party', (
      select count(*) from public.club_quest_members qm
      join public.club_quests q on q.id = qm.quest_id
      where qm.user_id = p_user and q.completed_at is not null
    )
  );
$$;

-- ---------------------------------------------------------------------------
-- F40: moving a book between shelves keeps it your own book
-- ---------------------------------------------------------------------------

drop policy collection_books_update_own on public.collection_books;
create policy collection_books_update_own on public.collection_books for update to authenticated
  using (exists (select 1 from public.collections c where c.id = collection_id and c.user_id = auth.uid()))
  with check (
    exists (select 1 from public.collections c where c.id = collection_id and c.user_id = auth.uid())
    and exists (select 1 from public.user_books ub where ub.id = user_book_id and ub.user_id = auth.uid())
  );

-- ---------------------------------------------------------------------------
-- F42: a wishlist overlap needs two people other than you
-- ---------------------------------------------------------------------------
-- Otherwise wanting every book would show you each clubmate's whole list.

create or replace function public.club_wishlist_overlap(p_club uuid, p_limit int default 50)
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
$$;

-- ---------------------------------------------------------------------------
-- F14 groundwork: "did I add this book?" without reading who added it
-- ---------------------------------------------------------------------------
-- books.created_by stays readable for now because iPhone builds already in people's hands
-- read it. New code asks this instead; the column grant can go once those builds are gone.

create function public.book_added_by_me(p_book uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select b.created_by = auth.uid() from public.books b where b.id = p_book), false);
$$;
revoke execute on function public.book_added_by_me(uuid) from public, anon;
grant execute on function public.book_added_by_me(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- F26 / F36: a per-reader budget for the lookups that spend shared catalog quotas
-- ---------------------------------------------------------------------------

create table app.rate_counters (
  user_id uuid not null,
  bucket text not null,
  window_start timestamptz not null,
  hits int not null default 0,
  primary key (user_id, bucket, window_start)
);
revoke all on app.rate_counters from public, anon, authenticated;

-- True when the signed-in reader may make one more call of this kind now (and counts it).
--   book_search: 60 a minute, 1000 a day (full catalog searches; suggestions are free)
--   comics:      20 a minute, 300 a day (Metron lookups)
-- Everyone together also gets 25 Metron calls a minute (Metron allows 30).
create function public.take_rate_limit(p_bucket text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_minute timestamptz := date_trunc('minute', now());
  v_day timestamptz := date_trunc('day', now());
  v_per_minute int;
  v_per_day int;
  v_hits int;
begin
  if v_user is null then
    return false;
  end if;
  case p_bucket
    when 'book_search' then v_per_minute := 60; v_per_day := 1000;
    when 'comics' then v_per_minute := 20; v_per_day := 300;
    else raise exception 'unknown rate limit' using errcode = '22023';
  end case;

  -- Old windows go as the reader makes new calls.
  delete from app.rate_counters
  where user_id = v_user and bucket = p_bucket and window_start < now() - interval '2 minutes';

  insert into app.rate_counters as c (user_id, bucket, window_start, hits) values (v_user, p_bucket, v_minute, 1)
    on conflict (user_id, bucket, window_start) do update set hits = c.hits + 1
    returning hits into v_hits;
  if v_hits > v_per_minute then
    return false;
  end if;
  -- The day's count lives in a row keyed by the start of the day (a bucket of its own).
  insert into app.rate_counters as c (user_id, bucket, window_start, hits) values (v_user, p_bucket || ':day', v_day, 1)
    on conflict (user_id, bucket, window_start) do update set hits = c.hits + 1
    returning hits into v_hits;
  delete from app.rate_counters
  where user_id = v_user and bucket = p_bucket || ':day' and window_start < v_day;
  if v_hits > v_per_day then
    return false;
  end if;

  if p_bucket = 'comics' then
    insert into app.rate_counters as c (user_id, bucket, window_start, hits)
      values ('00000000-0000-0000-0000-000000000000', 'comics:all', v_minute, 1)
      on conflict (user_id, bucket, window_start) do update set hits = c.hits + 1
      returning hits into v_hits;
    delete from app.rate_counters
    where user_id = '00000000-0000-0000-0000-000000000000' and bucket = 'comics:all'
      and window_start < now() - interval '2 minutes';
    if v_hits > 25 then
      return false;
    end if;
  end if;
  return true;
end;
$$;
revoke execute on function public.take_rate_limit(text) from public, anon;
grant execute on function public.take_rate_limit(text) to authenticated;
