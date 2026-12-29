-- Reviews friends can answer (web + iPhone).
--
-- A rating or a review was two columns nobody could answer: it showed on the book's page and
-- nowhere else, and cheers went only to a progress log or a stamp. Now:
--
--   * A finished, rated or reviewed book is one row in friends' Activity (public.review_feed),
--     the finish and what its reader thought of it together.
--   * The three cheers work on it: a cheer's third subject is the reader's copy (user_book_id).
--     Cheers given to the finish itself, before any stars, count with them.
--   * Friends and clubmates answer under it: public.review_replies, one flat thread for each
--     copy. Whoever may see the copy may read the thread; only the reader's friends and
--     clubmates (and the reader) may write in it; a writer removes their own reply and the
--     reviewer removes any; every reply can be reported.
--   * Somebody partway through the same book gets how far they are with the card, so both apps
--     keep the review and its replies covered until they finish or ask to see them. A buddy's
--     review still waits until you finish too, as on the book's page (book_people).
--   * Notifications: `review_reply` (to the reviewer and to those who wrote in the thread, in
--     the "Replies to you" group) and `friend_review` (a friend wrote a review; only for people
--     who switched "Friends' reviews" on, which is off to begin with).
--
-- Nothing here reads past the tables' rules: the three functions the apps call run with the
-- caller's rights, so user_books, cheers and review_replies decide what each person is shown.

-- ---------------------------------------------------------------------------
-- When a review went to friends
-- ---------------------------------------------------------------------------

-- reviewed_at moves with every edit (a typo, a mood), which would put an old review back on
-- top of Activity each time. This is stamped once for the stars and once more for the first
-- words, and stays put after that.
alter table public.user_books add column review_shared_at timestamptz;

create index user_books_review_shared_idx on public.user_books (user_id, review_shared_at desc)
  where review_shared_at is not null;

create function app.user_books_review_shared()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.rating is null and new.review is null then
    new.review_shared_at := null;
  elsif (old.rating is null and old.review is null) or (old.review is null and new.review is not null) then
    new.review_shared_at := now();
  elsif new.review_shared_at is null then
    -- A review from before this column: it stays where it was.
    new.review_shared_at := coalesce(old.reviewed_at, now());
  end if;
  return new;
end;
$$;

-- Updates only: a copy that arrives with its stars already on it is an import, and a
-- library of past reads is not news.
create trigger user_books_review_shared before update of rating, review on public.user_books
  for each row execute function app.user_books_review_shared();

/** When a copy's stars or words went to friends; a review from before review_shared_at keeps its old time. */
create function app.review_shared_time(c public.user_books)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select coalesce(
    c.review_shared_at,
    case when c.import_id is null and (c.rating is not null or c.review is not null) then c.reviewed_at end
  );
$$;

/** When a copy last belonged in Activity: its review, or the finish that came after it. */
create function app.review_time(c public.user_books)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select greatest(
    app.review_shared_time(c),
    (select max(e.created_at) from public.progress_events e where e.user_book_id = c.id and e.percent >= 100)
  );
$$;

grant execute on function app.review_shared_time(public.user_books), app.review_time(public.user_books) to authenticated;

-- ---------------------------------------------------------------------------
-- Cheers on a finished or reviewed book
-- ---------------------------------------------------------------------------

alter table public.cheers
  add column user_book_id uuid references public.user_books (id) on delete cascade,
  drop constraint cheers_one_subject,
  add constraint cheers_one_subject check (num_nonnulls(progress_event_id, user_achievement_id, user_book_id) = 1),
  add constraint cheers_copy_unique unique (user_book_id, from_user, emoji);

create index cheers_copy_idx on public.cheers (user_book_id) where user_book_id is not null;

/** A copy friends can cheer and answer: finished or put down, or with stars or words on it. Never a private one. */
create function app.is_answerable(c public.user_books)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select not c.private and (c.status in ('finished', 'did_not_finish') or c.rating is not null or c.review is not null);
$$;

grant execute on function app.is_answerable(public.user_books) to authenticated;

-- As before, plus the copy.
create or replace function app.cheers_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
begin
  if new.user_achievement_id is not null then
    -- Only achievements earned along the way, not the backfill.
    select ua.user_id into v_owner from public.user_achievements ua
    where ua.id = new.user_achievement_id and not ua.backfilled;
  elsif new.user_book_id is not null then
    select ub.user_id into v_owner from public.user_books ub
    where ub.id = new.user_book_id and app.is_answerable(ub);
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
$$;

/** What a copy shows friends: 'review' (words), 'rating' (stars alone) or 'finish' (neither yet). */
create function app.review_part(c public.user_books)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when c.review is not null then 'review' when c.rating is not null then 'rating' else 'finish' end;
$$;

grant execute on function app.review_part(public.user_books) to authenticated;

-- As before, plus the copy: which book, and whether its review, its stars or its finish was cheered.
create or replace function app.notify_cheers()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_book uuid;
  v_title text;
  v_key text;
  v_level int;
  v_part text;
begin
  if new.user_achievement_id is not null then
    select ua.key, ua.level into v_key, v_level from public.user_achievements ua where ua.id = new.user_achievement_id;
  elsif new.user_book_id is not null then
    select ub.book_id, b.title, app.review_part(ub) into v_book, v_title, v_part
    from public.user_books ub join public.books b on b.id = ub.book_id
    where ub.id = new.user_book_id;
  else
    select e.book_id, b.title into v_book, v_title
    from public.progress_events e join public.books b on b.id = e.book_id
    where e.id = new.progress_event_id;
  end if;
  perform app.notify(
    new.to_user, 'cheer', new.from_user, null, null,
    jsonb_build_object(
      'emoji', new.emoji,
      'progress_event_id', new.progress_event_id,
      'user_book_id', new.user_book_id,
      'part', v_part,
      'book_id', v_book,
      'book_title', v_title,
      'achievement_key', v_key,
      'achievement_level', v_level
    ),
    'cheer'
  );
  return null;
end;
$$;

/**
 * Takes your cheer back from a friend's finished or reviewed book: from the copy, and from
 * its finish in the log, where a cheer given before the stars still counts.
 */
create function public.uncheer_review(p_user_book uuid, p_emoji text)
returns void
language sql
set search_path = ''
as $$
  delete from public.cheers c
  where c.from_user = auth.uid() and c.emoji = p_emoji
    and (
      c.user_book_id = p_user_book
      or c.progress_event_id in (select e.id from public.progress_events e where e.user_book_id = p_user_book and e.percent >= 100)
    );
$$;

revoke execute on function public.uncheer_review(uuid, text) from public, anon;
grant execute on function public.uncheer_review(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Replies under a review
-- ---------------------------------------------------------------------------

create table public.review_replies (
  id uuid primary key default gen_random_uuid(),
  user_book_id uuid not null references public.user_books (id) on delete cascade,
  -- Whose review it is: filled in, so the rules below needn't look the copy up for it.
  reviewer_id uuid not null references public.profiles (id) on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now(),
  constraint review_replies_body_length check (char_length(body) between 1 and 1000)
);

create index review_replies_copy_idx on public.review_replies (user_book_id, created_at);
create index review_replies_author_idx on public.review_replies (author_id, created_at desc);

alter table public.review_replies enable row level security;

-- Whoever may see the copy may read what is under it (user_books' own rule answers inside
-- the subquery: a private copy, a closed shelf or a block hides the thread with the review).
-- Never across a block: not the writer's from you, nor a writer the reviewer blocked.
create policy review_replies_select on public.review_replies for select to authenticated
  using (
    not app.is_blocked_pair((select auth.uid()), author_id)
    and not app.is_blocked_pair(reviewer_id, author_id)
    and exists (select 1 from public.user_books ub where ub.id = review_replies.user_book_id)
  );

-- Who may write is decided in review_replies_fill.
create policy review_replies_insert_own on public.review_replies for insert to authenticated
  with check (author_id = (select auth.uid()));

-- Your own reply, or any reply under your review.
create policy review_replies_delete on public.review_replies for delete to authenticated
  using (author_id = (select auth.uid()) or reviewer_id = (select auth.uid()));

revoke all on public.review_replies from anon, authenticated;
grant select, insert, delete on public.review_replies to authenticated;
grant all on public.review_replies to service_role;

create function app.review_replies_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_copy public.user_books;
begin
  new.author_id := auth.uid();
  new.created_at := now();
  new.body := btrim(new.body);
  select * into v_copy from public.user_books ub where ub.id = new.user_book_id;
  -- The reviewer, or one of their friends and clubmates who may see their books. Not anyone
  -- who can merely see an open shelf.
  if v_copy.id is null or not (
    v_copy.user_id = auth.uid()
    or (app.is_answerable(v_copy) and v_copy.user_id in (select app.my_people()))
  ) then
    raise exception 'review not found' using errcode = '42501';
  end if;
  new.reviewer_id := v_copy.user_id;
  -- Plenty for a long evening of talk; stops a flood.
  if (select count(*) from public.review_replies r
      where r.author_id = new.author_id and r.created_at > now() - interval '1 day') >= 100 then
    raise exception 'review_reply_rate_limit' using errcode = 'P0001',
      hint = 'You''ve written a lot of replies today. Try again tomorrow.';
  end if;
  return new;
end;
$$;

create trigger review_replies_fill before insert on public.review_replies
  for each row execute function app.review_replies_fill();

create trigger review_replies_last_active after insert on public.review_replies
  for each statement execute function app.touch_last_active_trigger();

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'nomination_removed', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report',
  'club_invite',
  'club_owner',
  'duel_challenge', 'duel_accepted', 'duel_result',
  'club_quest',
  'club_goal',
  'feedback',
  'guestbook',
  'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached',
  'buddy_invite', 'buddy_joined', 'buddy_week',
  'finish_behind',
  'message', 'club_message', 'message_reply',
  'loan_request', 'loan_lent', 'loan_asked_back', 'loan_due', 'loan_past_due', 'loan_more_time', 'loan_returned',
  'file_request', 'file_lent', 'file_asked_back',
  'review_reply', 'friend_review'
));

-- As before, plus these two.
create or replace function app.notification_category(p_kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind in ('reply', 'review_reply') then 'replies'
    when p_kind = 'friend_review' then 'reviews'
    when p_kind = 'discussion' then 'discussion'
    when p_kind like 'meeting_%' then 'meetings'
    when p_kind in ('friend_request', 'friend_accepted', 'club_invite', 'guestbook',
                    'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached')
      or p_kind like 'duel_%' or p_kind like 'buddy_%' or p_kind like 'loan_%' or p_kind like 'file_%' then 'friends'
    when p_kind = 'cheer' then 'cheers'
    when app.is_message_kind(p_kind) then 'messages'
    else 'clubs'
  end;
$$;

-- A reply tells the reviewer, and everyone who wrote in the thread before and may still see
-- it. Unread ones about the same review fold into one ("Jo and 2 others replied...").
create function app.notify_review_reply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_copy public.user_books;
  v_title text;
  v_data jsonb;
  v_to uuid;
begin
  if tg_op = 'DELETE' then
    -- A reply taken back: the news of it goes too, unless more has folded into it since.
    delete from public.notifications n
    where n.kind = 'review_reply' and n.subject_id = old.user_book_id and n.read_at is null
      and n.data ->> 'reply_id' = old.id::text and coalesce((n.data ->> 'count')::int, 1) <= 1;
    return old;
  end if;
  begin
    select * into v_copy from public.user_books ub where ub.id = new.user_book_id;
    select b.title into v_title from public.books b where b.id = v_copy.book_id;
    v_data := jsonb_build_object(
      'user_book_id', new.user_book_id,
      'reply_id', new.id,
      'book_id', v_copy.book_id,
      'book_title', v_title,
      'part', app.review_part(v_copy),
      'reviewer_id', new.reviewer_id,
      'reviewer_name', app.display_name_of(new.reviewer_id),
      'snippet', left(new.body, 140)
    );
    for v_to in
      select new.reviewer_id
      union
      select r.author_id from public.review_replies r
      where r.user_book_id = new.user_book_id and r.id <> new.id
        and not v_copy.private and app.reader_visible_to(r.author_id, new.reviewer_id)
    loop
      -- app.notify leaves out the writer themselves and anyone across a block from them.
      perform app.notify(
        v_to, 'review_reply', new.author_id, null, new.user_book_id,
        v_data || jsonb_build_object('yours', v_to = new.reviewer_id),
        'review_reply:' || new.user_book_id
      );
    end loop;
  exception when others then
    raise warning 'review reply notification failed: %', sqlerrm;
  end;
  return new;
end;
$$;

create trigger review_replies_notify after insert or delete on public.review_replies
  for each row execute function app.notify_review_reply();

-- A friend's first words about a book, for friends who asked to hear ("Friends' reviews" in
-- Settings, off to begin with). Everybody else finds it in Activity and gets nothing here.
create function app.notify_friend_review()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_title text;
  v_to uuid;
begin
  begin
    select b.title into v_title from public.books b where b.id = new.book_id;
    for v_to in
      select s.user_id
      from public.friendships f
      join public.user_settings s
        on s.user_id = case when f.requester_id = new.user_id then f.addressee_id else f.requester_id end
      where f.status = 'accepted' and new.user_id in (f.requester_id, f.addressee_id)
        and ((s.notify -> 'reviews' ->> 'push') = 'true' or (s.notify -> 'reviews' ->> 'email') = 'true')
        and app.reader_visible_to(s.user_id, new.user_id)
    loop
      perform app.notify(
        v_to, 'friend_review', new.user_id, null, new.id,
        jsonb_build_object('user_book_id', new.id, 'book_id', new.book_id, 'book_title', v_title),
        'friend_review:' || new.user_id
      );
    end loop;
  exception when others then
    raise warning 'friend review notification failed: %', sqlerrm;
  end;
  return null;
end;
$$;

create trigger user_books_review_notify after update of review on public.user_books
  for each row when (old.review is null and new.review is not null and not new.private)
  execute function app.notify_friend_review();

-- ---------------------------------------------------------------------------
-- What the apps read
-- ---------------------------------------------------------------------------

/**
 * A finished, rated or reviewed copy as a card: who, which book (wearing their cover), what
 * they thought, the cheers on it, how many answered and the newest answer, and how far the
 * caller is in the same book when they are still reading it with the spoiler shield on.
 * Runs with the caller's rights.
 */
create function app.review_card(c public.user_books)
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
      and (ub.book_id = c.book_id or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key(c.book_id))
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

grant execute on function app.review_card(public.user_books) to authenticated;

/**
 * Friends' Activity: the books these readers finished, rated or reviewed lately, newest
 * first, one card for each reader and book. No more than three from one reader on one day,
 * so somebody rating a shelf of old reads doesn't bury everyone else.
 */
create function public.review_feed(p_users uuid[], p_days int default 14, p_limit int default 20)
returns setof jsonb
language sql
stable
set search_path = ''
as $$
  with recent as (
    select c, app.review_time(c) as shown_at
    from public.user_books c
    where c.user_id = any (p_users) and c.user_id <> auth.uid() and app.is_answerable(c)
  ),
  ranked as (
    select r.c, r.shown_at, row_number() over (partition by (r.c).user_id, (r.shown_at at time zone 'UTC')::date order by r.shown_at desc) as nth
    from recent r
    where r.shown_at > now() - make_interval(days => least(greatest(p_days, 1), 90))
  )
  select app.review_card(r.c)
  from ranked r
  where r.nth <= 3
  order by r.shown_at desc
  limit least(greatest(p_limit, 1), 100);
$$;

/**
 * What readers you can see made of one book: a card for everyone who finished, rated or
 * reviewed it, yours included, newest first. The book's page adds the cheers and answers from
 * these.
 */
create function public.book_reviews(p_book uuid, p_limit int default 30)
returns setof jsonb
language sql
stable
set search_path = ''
as $$
  select app.review_card(c)
  from public.user_books c
  where c.book_id = p_book and app.is_answerable(c)
  order by coalesce(app.review_time(c), c.updated_at) desc
  limit least(greatest(p_limit, 1), 100);
$$;

/** One review with everything under it, oldest reply first. Nothing when the caller may not see the copy. */
create function public.review_thread(p_user_book uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'review', app.review_card(c),
    'replies', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', r.id,
          'author', jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url),
          'body', r.body,
          'created_at', r.created_at
        ) order by r.created_at, r.id
      )
      from public.review_replies r join public.profiles p on p.id = r.author_id
      where r.user_book_id = c.id
    ), '[]'::jsonb)
  )
  from public.user_books c
  where c.id = p_user_book and (c.user_id = auth.uid() or app.is_answerable(c));
$$;

revoke execute on function public.review_feed(uuid[], int, int), public.book_reviews(uuid, int), public.review_thread(uuid) from public, anon;
grant execute on function public.review_feed(uuid[], int, int), public.book_reviews(uuid, int), public.review_thread(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Reports
-- ---------------------------------------------------------------------------

-- As before, plus a reply under a review: only somebody else's, under a review you may see.
create or replace function app.reports_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.reporter_id := auth.uid();
  new.status := 'open';
  new.resolved_by := null;
  new.resolved_at := null;
  new.resolution_note := null;
  new.club_id := case new.subject_type::text
    when 'comment' then (select club_id from public.comments where id = new.subject_id)
    when 'meeting' then (select club_id from public.meetings where id = new.subject_id)
    when 'message' then (select c.club_id from public.messages m join public.conversations c on c.id = m.conversation_id where m.id = new.subject_id)
    -- Club-level reports go to app operators, not the club's own admins.
    else null
  end;

  if new.subject_type = 'comment' and new.club_id is null then
    raise exception 'unknown comment' using errcode = '23503';
  end if;
  if new.subject_type = 'meeting' and new.club_id is null then
    raise exception 'unknown meeting' using errcode = '23503';
  end if;
  if new.subject_type = 'user' and not exists (select 1 from public.profiles where id = new.subject_id) then
    raise exception 'unknown user' using errcode = '23503';
  end if;
  if new.subject_type = 'club' and not exists (select 1 from public.clubs where id = new.subject_id) then
    raise exception 'unknown club' using errcode = '23503';
  end if;
  -- Only a quote its reader shares, from a reader whose shelf the reporter can see.
  if new.subject_type::text = 'quote' and not exists (
    select 1 from public.quotes q
    where q.id = new.subject_id and q.visibility = 'shelf' and q.user_id in (select app.visible_readers())
  ) then
    raise exception 'unknown quote' using errcode = '23503';
  end if;
  -- Only a note the reporter can see: on their own page, or on a page whose library they can see.
  if new.subject_type::text = 'guestbook' and not exists (
    select 1 from public.guestbook_entries g
    where g.id = new.subject_id
      and (g.profile_id = auth.uid() or app.can_see_reader(g.profile_id))
  ) then
    raise exception 'unknown guestbook note' using errcode = '23503';
  end if;
  -- Only a note sent to the reporter that they can read: a recommendation, or a note at a
  -- spot they have reached (friend_notes_select withholds the rest).
  if new.subject_type::text = 'friend_note' and not exists (
    select 1 from public.friend_notes n where n.id = new.subject_id and n.recipient_id = auth.uid()
  ) then
    raise exception 'unknown note' using errcode = '23503';
  end if;
  -- Only somebody else's message, and one whose words the reporter can read.
  if new.subject_type::text = 'message' and not exists (
    select 1 from public.messages m
    where m.id = new.subject_id and m.kind = 'text' and m.author_id <> auth.uid()
      and app.can_read_conversation(m.conversation_id)
      and app.message_state(m, case when m.book_id is not null then app.chat_place(m.book_id) end) = 'open'
  ) then
    raise exception 'unknown message' using errcode = '23503';
  end if;
  -- Only somebody else's reply, under a review the reporter may see.
  if new.subject_type::text = 'review_reply' and not exists (
    select 1 from public.review_replies r
    join public.user_books ub on ub.id = r.user_book_id
    where r.id = new.subject_id and r.author_id <> auth.uid()
      and (r.reviewer_id = auth.uid() or (not ub.private and app.can_see_reader(r.reviewer_id)))
  ) then
    raise exception 'unknown reply' using errcode = '23503';
  end if;
  -- You can only report what you can see.
  if new.club_id is not null and not app.is_club_member(new.club_id) then
    raise exception 'not a member of that club' using errcode = '42501';
  end if;
  return new;
end;
$$;

-- As before, plus the reply's words and who wrote it.
create or replace function public.operator_reports(p_limit integer default 100)
returns table (id uuid, subject_type text, subject_id uuid, reason text, details text, status text, resolution_note text, created_at timestamp with time zone, reporter_name text, club_id uuid, club_name text, target_user_id uuid, target_name text, target_username text, content text, content_gone boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not app.is_operator() then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  return query
  select
    r.id,
    r.subject_type::text,
    r.subject_id,
    r.reason::text,
    r.details,
    r.status::text,
    r.resolution_note,
    r.created_at,
    rp.display_name,
    coalesce(r.club_id, cl.id),
    coalesce(rc.name, cl.name),
    t.id,
    t.display_name,
    t.username,
    case r.subject_type::text
      when 'comment' then nullif(c.body, '')
      when 'meeting' then concat_ws(' · ', m.title, m.location, m.video_url, m.notes)
      when 'club' then concat_ws(' · ', cl.name, cl.description)
      when 'user' then concat_ws(' · ', t.display_name, '@' || t.username, t.bio, pp.status_text, pp.theme_note)
      when 'quote' then concat_ws(' · ', qt.body, qt.note)
      when 'guestbook' then gb.body
      when 'friend_note' then fn.body
      when 'review_reply' then rr.body
      -- As it was when it was reported, with what was said just before it.
      when 'message' then (
        select max(s.body) filter (where s.message_id = r.subject_id)
          || coalesce(E'\n\nJust before it:\n' || string_agg(s.author_name || ': ' || s.body, E'\n' order by s.sent_at) filter (where s.message_id <> r.subject_id), '')
        from app.report_messages s where s.report_id = r.id
      )
    end,
    case r.subject_type::text
      when 'comment' then c.id is null or c.deleted_at is not null
      when 'meeting' then m.id is null
      when 'club' then cl.id is null
      when 'user' then t.id is null
      when 'quote' then qt.id is null
      when 'guestbook' then gb.id is null
      when 'friend_note' then fn.id is null
      when 'review_reply' then rr.id is null
      when 'message' then msg.id is null or msg.deleted_at is not null
    end
  from public.reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.clubs rc on rc.id = r.club_id
  left join public.comments c on r.subject_type::text = 'comment' and c.id = r.subject_id
  left join public.meetings m on r.subject_type::text = 'meeting' and m.id = r.subject_id
  left join public.clubs cl on r.subject_type::text = 'club' and cl.id = r.subject_id
  left join public.quotes qt on r.subject_type::text = 'quote' and qt.id = r.subject_id
  left join public.guestbook_entries gb on r.subject_type::text = 'guestbook' and gb.id = r.subject_id
  left join public.friend_notes fn on r.subject_type::text = 'friend_note' and fn.id = r.subject_id
  left join public.review_replies rr on r.subject_type::text = 'review_reply' and rr.id = r.subject_id
  left join public.messages msg on r.subject_type::text = 'message' and msg.id = r.subject_id
  left join public.profiles t on t.id = case r.subject_type::text
    when 'user' then r.subject_id
    when 'comment' then c.author_id
    when 'meeting' then m.created_by
    when 'club' then cl.created_by
    when 'quote' then qt.user_id
    when 'guestbook' then gb.author_id
    when 'friend_note' then fn.author_id
    when 'review_reply' then rr.author_id
    when 'message' then msg.author_id
  end
  left join public.profile_pages pp on r.subject_type::text = 'user' and pp.user_id = r.subject_id
  order by (r.status = 'open') desc, r.created_at desc
  limit greatest(1, least(p_limit, 500));
end;
$$;

-- As before, plus "remove" for a reply.
create or replace function public.operator_resolve_report(p_report uuid, p_action text, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.reports;
  v_status public.report_status;
  v_note text;
begin
  if not app.is_operator() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select * into r from public.reports where id = p_report;
  if not found then
    raise exception 'unknown report' using errcode = '23503';
  end if;

  if p_action = 'dismiss' then
    v_status := 'dismissed';
    v_note := p_note;
  elsif p_action = 'handled' then
    v_status := 'actioned';
    v_note := p_note;
  elsif p_action = 'suspended' then
    v_status := 'actioned';
    v_note := coalesce(p_note, 'Account suspended');
  elsif p_action = 'remove' then
    v_status := 'actioned';
    v_note := coalesce(p_note, 'Content removed');
    if r.subject_type::text = 'comment' then
      perform set_config('app.operator_removing', r.subject_id::text, true);
      update public.comments set body = '', deleted_at = now()
      where id = r.subject_id and deleted_at is null;
      perform set_config('app.operator_removing', '', true);
    elsif r.subject_type::text = 'meeting' then
      delete from public.meetings where id = r.subject_id;
    elsif r.subject_type::text = 'club' then
      delete from public.clubs where id = r.subject_id;
    elsif r.subject_type::text = 'quote' then
      delete from public.quotes where id = r.subject_id;
    elsif r.subject_type::text = 'guestbook' then
      delete from public.guestbook_entries where id = r.subject_id;
    elsif r.subject_type::text = 'friend_note' then
      delete from public.friend_notes where id = r.subject_id;
    elsif r.subject_type::text = 'review_reply' then
      delete from public.review_replies where id = r.subject_id;
    elsif r.subject_type::text = 'message' then
      update public.messages set body = null, deleted_at = now(), edited_at = null where id = r.subject_id and deleted_at is null;
      delete from public.message_reactions where message_id = r.subject_id;
    else
      raise exception 'nothing to remove for a person' using errcode = '22023';
    end if;
  else
    raise exception 'unknown action' using errcode = '22023';
  end if;

  update public.reports
  set status = v_status, resolution_note = left(v_note, 2000), resolved_by = auth.uid(), resolved_at = now()
  where status = 'open'
    and (id = r.id or (subject_type = r.subject_type and subject_id = r.subject_id));

  -- Nothing left to look at: clear the operators' "new report" notifications.
  if not exists (select 1 from public.reports where status = 'open') then
    update public.notifications set read_at = coalesce(read_at, now()) where kind = 'report';
  end if;
end;
$$;
