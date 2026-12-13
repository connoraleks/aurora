-- Production note: this migration first shipped as 20261224000100, a version the cover
-- re-check migration already used. Supabase ran its statements, then failed to record it
-- (duplicate version), so production already has everything below. The guard skips it
-- there and runs it everywhere else (fresh databases, tests, previews).
do $guard$
begin
  if to_regclass('public.discussion_visits') is not null then
    raise notice 'club cards migration already applied; skipping';
    return;
  end if;
  execute $sql$
-- Club cards that show what is going on, "New" markers in a discussion, and reactions.
--
-- 1. discussion_visits: when a member last opened a club book's discussion and where they were
--    in the book then. A comment is "new to you" if it was posted since, or if your reading
--    unlocked it since. Written only by visit_discussion().
-- 2. comment_reactions: Love, Laugh, Same and Wow on a comment. You can only see or add a
--    reaction on a comment you can see, so the spoiler gate on comments covers reactions too.
-- 3. club_cards(): one row per club you're in, for the Clubs list: the current read, your place
--    and the club's, the next meeting, new comments, and any open vote. Runs as the caller, so
--    row-level security decides what counts (readers who keep progress private are left out of
--    the average; comments ahead of you are never counted).

-- ---------------------------------------------------------------------------
-- Discussion visits
-- ---------------------------------------------------------------------------

create table public.discussion_visits (
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  club_book_id uuid not null references public.club_books (id) on delete cascade,
  -- The latest time they opened it, and their position in the book then.
  seen_at timestamptz not null default now(),
  seen_percent numeric(5, 2) not null default 0,
  -- The visit before this sitting: what "New" is measured against while they read the page.
  prev_seen_at timestamptz,
  prev_percent numeric(5, 2),
  primary key (user_id, club_book_id),
  constraint discussion_visits_seen_range check (seen_percent between 0 and 100),
  constraint discussion_visits_prev_range check (prev_percent is null or prev_percent between 0 and 100)
);

create index discussion_visits_club_book_idx on public.discussion_visits (club_book_id);

alter table public.discussion_visits enable row level security;

create policy discussion_visits_select_own on public.discussion_visits for select to authenticated
  using (user_id = auth.uid());

revoke all on public.discussion_visits from anon, authenticated;
grant select on public.discussion_visits to authenticated;
grant all on public.discussion_visits to service_role;

-- Everyone starts caught up: nothing already in a discussion is "new" on the day this ships.
insert into public.discussion_visits (user_id, club_book_id, seen_at, seen_percent)
select m.user_id, cb.id, now(), app.position_of(m.user_id, cb.book_id)
from public.club_memberships m
join public.club_books cb on cb.club_id = m.club_id
on conflict do nothing;

/**
 * Record that you opened a discussion. Returns what "new" means for this sitting: comments
 * posted after new_since, or anchored past unlocked_from (your reading has unlocked them since).
 * Opening it again within ten minutes keeps the same answer, so the markers don't vanish when
 * the page refreshes after you post or react.
 */
create function public.visit_discussion(p_club_book uuid)
returns table (new_since timestamptz, unlocked_from numeric)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_club uuid;
  v_book uuid;
  v_pos numeric;
  v_row public.discussion_visits%rowtype;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select cb.club_id, cb.book_id into v_club, v_book from public.club_books cb where cb.id = p_club_book;
  if v_club is null or not app.is_club_member(v_club) then
    return;
  end if;
  v_pos := app.viewer_position(v_book);

  select * into v_row from public.discussion_visits dv
  where dv.user_id = auth.uid() and dv.club_book_id = p_club_book
  for update;

  if not found then
    -- First time here: new is whatever was posted since they joined the club, and it stays
    -- that way for the rest of this sitting.
    insert into public.discussion_visits (user_id, club_book_id, seen_at, seen_percent, prev_seen_at)
    select auth.uid(), p_club_book, now(), v_pos, m.joined_at
    from public.club_memberships m
    where m.club_id = v_club and m.user_id = auth.uid()
    on conflict do nothing;
    return query
      select m.joined_at, null::numeric
      from public.club_memberships m
      where m.club_id = v_club and m.user_id = auth.uid();
  elsif v_row.seen_at < now() - interval '10 minutes' then
    update public.discussion_visits dv
    set prev_seen_at = v_row.seen_at, prev_percent = v_row.seen_percent, seen_at = now(), seen_percent = v_pos
    where dv.user_id = auth.uid() and dv.club_book_id = p_club_book;
    return query select v_row.seen_at, v_row.seen_percent;
  else
    update public.discussion_visits dv
    set seen_at = now(), seen_percent = v_pos
    where dv.user_id = auth.uid() and dv.club_book_id = p_club_book;
    return query select v_row.prev_seen_at, v_row.prev_percent;
  end if;
end;
$$;

revoke execute on function public.visit_discussion(uuid) from public, anon;
grant execute on function public.visit_discussion(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Reactions
-- ---------------------------------------------------------------------------

create table public.comment_reactions (
  comment_id uuid not null references public.comments (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  kind text not null,
  created_at timestamptz not null default now(),
  primary key (comment_id, user_id, kind),
  -- The list in src/domain/discussion.ts (REACTIONS), mirrored in the iPhone app.
  constraint comment_reactions_kind check (kind in ('love', 'laugh', 'same', 'wow'))
);

create index comment_reactions_user_idx on public.comment_reactions (user_id);

alter table public.comment_reactions enable row level security;

-- The subquery on comments runs under the reader's own row-level security, so a reaction is
-- only visible on a comment they can see (club member, at or behind their place in the book).
create policy comment_reactions_select on public.comment_reactions for select to authenticated
  using (
    not app.is_blocked_pair(auth.uid(), user_id)
    and exists (select 1 from public.comments c where c.id = comment_id)
  );
create policy comment_reactions_insert_own on public.comment_reactions for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (select 1 from public.comments c where c.id = comment_id and c.deleted_at is null)
  );
create policy comment_reactions_delete_own on public.comment_reactions for delete to authenticated
  using (user_id = auth.uid());

revoke all on public.comment_reactions from anon, authenticated;
grant select, insert, delete on public.comment_reactions to authenticated;
grant all on public.comment_reactions to service_role;

-- ---------------------------------------------------------------------------
-- Club cards
-- ---------------------------------------------------------------------------

create function public.club_cards()
returns table (
  club_id uuid,
  club_book_id uuid,
  book_id uuid,
  book_title text,
  book_authors text[],
  cover_url text,
  -- Your own place in the current read; null when it isn't in your library yet.
  my_percent numeric,
  my_status public.shelf_status,
  -- Across the members whose reading you can see (you included).
  average_percent numeric,
  readers int,
  new_comments int,
  meeting_id uuid,
  meeting_title text,
  meeting_starts_at timestamptz,
  meeting_timezone text,
  round_id uuid,
  round_status public.round_status,
  nominations int
)
language sql
stable
set search_path = ''
as $$
  select
    m.club_id,
    cur.id,
    cur.book_id,
    b.title,
    b.authors,
    coalesce(cur.cover_url, b.cover_url),
    case when mine.status = 'finished' then 100 else mine.progress_percent end,
    mine.status,
    race.average,
    coalesce(race.readers, 0),
    coalesce(news.n, 0),
    mt.id,
    mt.title,
    mt.starts_at,
    mt.timezone,
    r.id,
    r.status,
    coalesce(noms.n, 0)
  from public.club_memberships m
  left join lateral (
    select cb.id, cb.book_id, cb.cover_url
    from public.club_books cb
    where cb.club_id = m.club_id and cb.status = 'current'
    order by cb.start_on desc nulls last, cb.created_at desc
    limit 1
  ) cur on true
  left join public.books b on b.id = cur.book_id
  left join public.user_books mine on mine.user_id = m.user_id and mine.book_id = cur.book_id
  left join lateral (
    select
      round(avg(case when ub.status = 'finished' then 100 else ub.progress_percent end), 1) as average,
      count(*)::int as readers
    from public.club_memberships cm
    join public.user_books ub on ub.user_id = cm.user_id and ub.book_id = cur.book_id
    where cm.club_id = m.club_id
  ) race on cur.id is not null
  left join public.discussion_visits v on v.user_id = m.user_id and v.club_book_id = cur.id
  left join lateral (
    -- Comments you can read (row-level security) that you haven't seen: posted since your
    -- last visit, or unlocked by your reading since then.
    select count(*)::int as n
    from public.comments c
    where c.club_book_id = cur.id
      and c.author_id is distinct from m.user_id
      and c.deleted_at is null
      and c.hidden_at is null
      and (c.created_at > coalesce(v.seen_at, m.joined_at) or c.anchor_percent > coalesce(v.seen_percent, 100))
  ) news on cur.id is not null
  left join lateral (
    select mt.id, mt.title, mt.starts_at, mt.timezone
    from public.meetings mt
    where mt.club_id = m.club_id and coalesce(mt.ends_at, mt.starts_at + interval '2 hours') > now()
    order by mt.starts_at
    limit 1
  ) mt on true
  left join public.book_rounds r on r.club_id = m.club_id and r.status <> 'closed'
  left join lateral (
    select count(*)::int as n from public.round_nominations rn where rn.round_id = r.id
  ) noms on r.id is not null
  where m.user_id = auth.uid();
$$;

revoke execute on function public.club_cards() from public, anon;
grant execute on function public.club_cards() to authenticated;

$sql$;
end
$guard$;
