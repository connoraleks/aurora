-- Explorer counted every genre Open Library's subjects hinted at, up to four per book, so
-- one or two finished books could add five "genres" between them (a fantasy novel tagged
-- with adventure, politics and nature, say). It now counts each finished book's main genre
-- (books.subjects[1], the one most of its subjects point to), so "Finish books in 5
-- different genres" means five books, at least, of five different kinds.
--
-- Levels earned under the old count that the new one doesn't reach are taken back, along
-- with any cheers on them. They come back as soon as the reading supports them.

create or replace function app.social_achievement_values(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with finished as (
    select ub.book_id, ub.finished_on, b.subjects
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = p_user and ub.status = 'finished' and app.counts_as_book(ub.book_id)
  ),
  -- Past meetings about a club read, in clubs you belong to, and whether you'd finished it
  -- by the time the meeting started (any format: a logged finish or the finish date).
  meetings as (
    select m.id,
      exists (
        select 1 from public.meeting_rsvps r
        where r.meeting_id = m.id and r.user_id = p_user and r.response = 'going'
      ) as going,
      (
        exists (
          select 1 from public.progress_events e
          where e.user_id = p_user and e.book_id = cb.book_id and e.percent >= 100 and e.created_at <= m.starts_at
        )
        or exists (
          select 1 from public.user_books ub
          where ub.user_id = p_user and ub.book_id = cb.book_id and ub.status = 'finished'
            and ub.finished_on < (m.starts_at at time zone m.timezone)::date
        )
      ) as ready
    from public.meetings m
    join public.club_books cb on cb.id = m.club_book_id
    join public.club_memberships cm on cm.club_id = m.club_id and cm.user_id = p_user
    where m.starts_at <= now()
  ),
  -- Closed votes and the nomination that won each.
  winners as (
    select r.id as round_id, r.club_id, r.closed_at, n.book_id, n.nominated_by, n.from_overlap
    from public.book_rounds r
    join public.round_nominations n on n.round_id = r.id and n.book_id = r.winner_book_id
    where r.status = 'closed'
  )
  select jsonb_build_object(
    -- Each book's main genre only (see the note at the top).
    'explorer', (select count(distinct f.subjects[1]) from finished f where cardinality(f.subjects) > 0),
    'cheerleader', (select count(*) from public.cheers c where c.from_user = p_user),
    'crowd_favourite', (select count(*) from public.cheers c where c.to_user = p_user),
    'ready_for_book_club', (select count(*) from meetings where ready),
    'perfect_attendance', (select count(*) from meetings where ready and going),
    'conversation_starter', (
      select count(*) from public.comments c
      where c.author_id = p_user and c.parent_id is null and c.deleted_at is null and c.hidden_at is null
        and exists (
          select 1 from public.comments r
          where r.parent_id = c.id and r.author_id is distinct from p_user and r.deleted_at is null
        )
    ),
    -- A wishlist overlap you were part of (you'd shelved it and brought a list) won the vote.
    'matchmaker', (
      select count(*) from winners w
      where w.from_overlap
        and exists (select 1 from public.club_wishlists cw where cw.club_id = w.club_id and cw.user_id = p_user)
        and exists (
          select 1 from public.user_books ub
          where ub.user_id = p_user and ub.book_id = w.book_id and ub.created_at <= coalesce(w.closed_at, now())
        )
    ),
    'kingmaker', (select count(*) from winners w where w.nominated_by = p_user),
    -- People who joined a club through your invite and have put a book on their shelf.
    'recruiter', (
      select count(distinct j.user_id) from app.club_invite_joins j
      where j.inviter_id = p_user and j.user_id <> p_user
        and exists (select 1 from public.user_books ub where ub.user_id = j.user_id)
    ),
    -- The same book finished within a week of a friend.
    'buddy_read', (
      select count(distinct f.book_id) from finished f
      join public.user_books o on o.book_id = f.book_id and o.user_id <> p_user and o.status = 'finished'
      where f.finished_on is not null and o.finished_on is not null
        and abs(f.finished_on - o.finished_on) <= 7
        and app.are_friends(p_user, o.user_id)
    ),
    -- Joined within a month of the club starting, and the club has passed its first year.
    'founding_member', (
      select count(*) from public.club_memberships cm
      join public.clubs c on c.id = cm.club_id
      where cm.user_id = p_user
        and cm.joined_at <= c.created_at + interval '30 days'
        and c.created_at <= now() - interval '1 year'
    )
  );
$$;

-- Take back Explorer levels the main-genre count doesn't reach.
delete from public.user_achievements ua
using public.achievements a
where a.key = 'explorer'
  and ua.key = 'explorer'
  and ua.level > (
    select count(*)
    from unnest(a.thresholds) t
    where t <= coalesce((app.social_achievement_values(ua.user_id) ->> 'explorer')::int, 0)
  );
