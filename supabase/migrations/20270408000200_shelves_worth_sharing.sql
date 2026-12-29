-- Shelves worth sharing (web + iPhone).
--
-- A shelf was storage: a name, a description and an order, seen only inside its reader's
-- bookcase. Nobody could say anything about one, keep one, or add to one. Now:
--
--   * A shelf has a page of its own (public.shelf_page): whoever may see it gets its books in
--     the owner's order with their own place in each ("You've read 7 of 12").
--   * The owner can number the books, write a short note on each, and choose who sees the
--     shelf: the same people as their library (as before), only them, or anyone with the link,
--     account or not. The link shows the name, the notes and the books: never a rating, a
--     date, a cheer, a reply or a private book.
--   * Nothing posts by itself. "Share with friends" stamps shared_at once, which puts the
--     shelf in friends' Activity (public.shelf_feed).
--   * Friends cheer it (a cheer's fourth subject) and answer under it (public.shelf_replies,
--     the same rules as replies under a review).
--   * Anyone who can open it can put its books on their Want to read (add_shelf_to_list) or
--     keep a copy of their own (save_shelf_copy), which remembers where it came from and
--     never changes with the original.
--   * Friends suggest a book (public.shelf_suggestions); it joins the shelf only when the
--     owner says yes (decide_shelf_suggestion), and then says who suggested it.
--   * Notifications: `shelf_reply` (the "Replies to you" group), and `shelf_suggestion`,
--     `shelf_suggestion_added` and `shelf_copied` (the "Friends and invites" group). A cheer
--     on a shelf is a `cheer`.
--
-- Private copies are never named to anyone but their reader, here as everywhere
-- (supabase/tests/who-may-see.test.ts).

-- ---------------------------------------------------------------------------
-- What a shelf can be
-- ---------------------------------------------------------------------------

alter table public.collections
  add column visibility text not null default 'library',
  add column numbered boolean not null default false,
  add column shared_at timestamptz,
  add column copied_from uuid references public.collections (id) on delete set null,
  add column copied_from_user uuid references public.profiles (id) on delete set null,
  add constraint collections_visibility check (visibility in ('library', 'private', 'link'));

comment on column public.collections.visibility is
  'library: whoever may see the reader''s library (as before). private: only the reader. link: those people, and anyone who has the shelf''s address, signed in or not (public.shelf_page).';
comment on column public.collections.shared_at is
  'When the reader shared the shelf with friends: it shows in their Activity from then. Stamped once.';

create index collections_shared_idx on public.collections (user_id, shared_at desc) where shared_at is not null;
create index collections_copied_from_idx on public.collections (copied_from) where copied_from is not null;

alter table public.collection_books
  add column note text,
  add column suggested_by uuid references public.profiles (id) on delete set null,
  add constraint collection_books_note check (note is null or char_length(note) between 1 and 280);

-- These two tables grant column by column.
grant select (visibility, numbered, shared_at, copied_from, copied_from_user) on public.collections to authenticated;
grant insert (visibility, numbered, copied_from, copied_from_user) on public.collections to authenticated;
grant update (visibility, numbered, shared_at) on public.collections to authenticated;
grant select (note, suggested_by), insert (note, suggested_by), update (note, suggested_by) on public.collection_books to authenticated;

-- "Only me" hides a shelf from everyone else, whatever their library is set to.
alter policy collections_select on public.collections
  using (
    user_id = (select auth.uid())
    or (visibility <> 'private' and user_id in (select app.visible_readers()))
  );

alter policy collection_books_select on public.collection_books
  using (
    exists (
      select 1 from public.collections c
      where c.id = collection_books.collection_id
        and (c.user_id = (select auth.uid()) or (c.visibility <> 'private' and app.can_see_reader(c.user_id)))
    )
    and user_book_id not in (select app.hidden_copies())
  );

-- Sharing happens once and can't be moved (a shelf doesn't climb Activity again by being
-- shared twice), and only the copy function says where a shelf came from.
create function app.collections_sharing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.shared_at := null;
    if new.copied_from is null or coalesce(current_setting('app.shelf_copy', true), '') <> new.copied_from::text then
      new.copied_from := null;
      new.copied_from_user := null;
    end if;
    return new;
  end if;
  -- The original going away empties these; nothing else changes them.
  if new.copied_from is not null then new.copied_from := old.copied_from; end if;
  if new.copied_from_user is not null then new.copied_from_user := old.copied_from_user; end if;
  if old.shared_at is not null then
    new.shared_at := old.shared_at;
  elsif new.shared_at is not null then
    if new.visibility = 'private' then
      raise exception 'shelf_private' using errcode = 'P0001', hint = 'A shelf only you can see can''t be shared.';
    end if;
    if not exists (
      select 1 from public.collection_books cb join public.user_books ub on ub.id = cb.user_book_id
      where cb.collection_id = new.id and not ub.private
    ) then
      raise exception 'shelf_empty' using errcode = 'P0001', hint = 'Put a book on the shelf first.';
    end if;
    new.shared_at := now();
  end if;
  return new;
end;
$$;

create trigger collections_sharing before insert or update on public.collections
  for each row execute function app.collections_sharing();

-- "Suggested by Sam" is only ever said of somebody who suggested a book for this shelf.
create function app.collection_books_suggested()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.note := nullif(btrim(new.note), '');
  if new.suggested_by is not null and (tg_op = 'INSERT' or new.suggested_by is distinct from old.suggested_by) then
    if not exists (
      select 1 from public.shelf_suggestions s
      where s.collection_id = new.collection_id and s.from_user = new.suggested_by
    ) then
      new.suggested_by := null;
    end if;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Who may open a shelf
-- ---------------------------------------------------------------------------

/**
 * What the caller is to a shelf: 'owner'; 'friend' (may see the reader's library, so the shelf
 * with its cheers and replies); 'link' (signed in, and has the address of a shelf set to
 * anyone with the link); 'guest' (the same, signed out); or null, when it isn't theirs to see.
 */
create function app.shelf_role(c public.collections)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when c.user_id = auth.uid() then 'owner'
    when c.visibility = 'private' then null
    when auth.uid() is not null and app.is_blocked_pair(auth.uid(), c.user_id) then null
    when app.can_see_reader(c.user_id) then 'friend'
    when c.visibility = 'link' then case when auth.uid() is null then 'guest' else 'link' end
  end;
$$;

revoke execute on function app.shelf_role(public.collections) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Cheers on a shelf
-- ---------------------------------------------------------------------------

alter table public.cheers
  add column collection_id uuid references public.collections (id) on delete cascade,
  drop constraint cheers_one_subject,
  add constraint cheers_one_subject check (num_nonnulls(progress_event_id, user_achievement_id, user_book_id, collection_id) = 1),
  add constraint cheers_shelf_unique unique (collection_id, from_user, emoji);

create index cheers_shelf_idx on public.cheers (collection_id) where collection_id is not null;

-- As before, plus the shelf.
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
  elsif new.collection_id is not null then
    select c.user_id into v_owner from public.collections c
    where c.id = new.collection_id and c.visibility <> 'private';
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

-- As before, plus the shelf: which one, by name.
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
  v_shelf text;
begin
  if new.user_achievement_id is not null then
    select ua.key, ua.level into v_key, v_level from public.user_achievements ua where ua.id = new.user_achievement_id;
  elsif new.user_book_id is not null then
    select ub.book_id, b.title, app.review_part(ub) into v_book, v_title, v_part
    from public.user_books ub join public.books b on b.id = ub.book_id
    where ub.id = new.user_book_id;
  elsif new.collection_id is not null then
    select c.name into v_shelf from public.collections c where c.id = new.collection_id;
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
      'collection_id', new.collection_id,
      'shelf_name', v_shelf,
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

-- ---------------------------------------------------------------------------
-- Replies under a shelf
-- ---------------------------------------------------------------------------

create table public.shelf_replies (
  id uuid primary key default gen_random_uuid(),
  collection_id uuid not null references public.collections (id) on delete cascade,
  -- Whose shelf it is: filled in, so the rules below needn't look the shelf up for it.
  owner_id uuid not null references public.profiles (id) on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now(),
  constraint shelf_replies_body_length check (char_length(body) between 1 and 1000)
);

create index shelf_replies_shelf_idx on public.shelf_replies (collection_id, created_at);
create index shelf_replies_author_idx on public.shelf_replies (author_id, created_at desc);

alter table public.shelf_replies enable row level security;

-- Whoever may see the shelf in its reader's library may read what is under it (collections'
-- own rule answers inside the subquery: "Only me", a closed library or a block hides the
-- thread with the shelf). Never across a block, as under a review.
create policy shelf_replies_select on public.shelf_replies for select to authenticated
  using (
    not app.is_blocked_pair((select auth.uid()), author_id)
    and not app.is_blocked_pair(owner_id, author_id)
    and exists (select 1 from public.collections c where c.id = shelf_replies.collection_id)
  );

-- Who may write is decided in shelf_replies_fill.
create policy shelf_replies_insert_own on public.shelf_replies for insert to authenticated
  with check (author_id = (select auth.uid()));

-- Your own reply, or any reply under your shelf.
create policy shelf_replies_delete on public.shelf_replies for delete to authenticated
  using (author_id = (select auth.uid()) or owner_id = (select auth.uid()));

revoke all on public.shelf_replies from anon, authenticated;
grant select, insert, delete on public.shelf_replies to authenticated;
grant all on public.shelf_replies to service_role;

create function app.shelf_replies_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shelf public.collections;
begin
  new.author_id := auth.uid();
  new.created_at := now();
  new.body := btrim(new.body);
  select * into v_shelf from public.collections c where c.id = new.collection_id;
  -- The owner, or one of their friends and clubmates who may see their library. Not anyone
  -- who merely has the link, or can see an open library.
  if v_shelf.id is null or not (
    v_shelf.user_id = auth.uid()
    or (v_shelf.visibility <> 'private' and v_shelf.user_id in (select app.my_people()))
  ) then
    raise exception 'shelf not found' using errcode = '42501';
  end if;
  new.owner_id := v_shelf.user_id;
  if (select count(*) from public.shelf_replies r
      where r.author_id = new.author_id and r.created_at > now() - interval '1 day') >= 100 then
    raise exception 'shelf_reply_rate_limit' using errcode = 'P0001',
      hint = 'You''ve written a lot of replies today. Try again tomorrow.';
  end if;
  return new;
end;
$$;

create trigger shelf_replies_fill before insert on public.shelf_replies
  for each row execute function app.shelf_replies_fill();

create trigger shelf_replies_last_active after insert on public.shelf_replies
  for each statement execute function app.touch_last_active_trigger();

-- ---------------------------------------------------------------------------
-- Suggestions
-- ---------------------------------------------------------------------------

create table public.shelf_suggestions (
  id uuid primary key default gen_random_uuid(),
  collection_id uuid not null references public.collections (id) on delete cascade,
  owner_id uuid not null references public.profiles (id) on delete cascade,
  from_user uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  note text,
  status text not null default 'pending',
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  constraint shelf_suggestions_note check (note is null or char_length(note) between 1 and 280),
  constraint shelf_suggestions_status check (status in ('pending', 'accepted', 'declined')),
  -- One go at a book from each friend: "Not this one" stays said.
  constraint shelf_suggestions_once unique (collection_id, from_user, book_id)
);

create index shelf_suggestions_owner_idx on public.shelf_suggestions (owner_id, created_at desc) where status = 'pending';
create index shelf_suggestions_from_idx on public.shelf_suggestions (from_user, created_at desc);

create trigger collection_books_suggested before insert or update on public.collection_books
  for each row execute function app.collection_books_suggested();

alter table public.shelf_suggestions enable row level security;

-- Between the friend who suggested and the shelf's owner; nobody else sees one.
create policy shelf_suggestions_select on public.shelf_suggestions for select to authenticated
  using (
    (from_user = (select auth.uid()) or owner_id = (select auth.uid()))
    and not app.is_blocked_pair(owner_id, from_user)
  );

-- Who may suggest, and what, is decided in shelf_suggestions_fill.
create policy shelf_suggestions_insert_own on public.shelf_suggestions for insert to authenticated
  with check (from_user = (select auth.uid()));

-- The owner answers (decide_shelf_suggestion).
create policy shelf_suggestions_update_owner on public.shelf_suggestions for update to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

-- Taking back one of yours that hasn't been answered.
create policy shelf_suggestions_delete_own on public.shelf_suggestions for delete to authenticated
  using (from_user = (select auth.uid()) and status = 'pending');

revoke all on public.shelf_suggestions from anon, authenticated;
grant select, delete on public.shelf_suggestions to authenticated;
grant insert (collection_id, book_id, note) on public.shelf_suggestions to authenticated;
grant update (status) on public.shelf_suggestions to authenticated;
grant all on public.shelf_suggestions to service_role;

create function app.shelf_suggestions_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shelf public.collections;
begin
  if tg_op = 'UPDATE' then
    -- Answered once, by the owner; nothing else about it changes.
    if old.status <> 'pending' or new.status not in ('accepted', 'declined') then
      raise exception 'suggestion already answered' using errcode = '22023';
    end if;
    new.decided_at := now();
    return new;
  end if;
  new.from_user := auth.uid();
  new.status := 'pending';
  new.decided_at := null;
  new.created_at := now();
  new.note := nullif(btrim(new.note), '');
  select * into v_shelf from public.collections c where c.id = new.collection_id;
  -- For a friend's or clubmate's shelf you can see. Your own takes books without asking.
  if v_shelf.id is null or v_shelf.user_id = auth.uid() or v_shelf.visibility = 'private'
     or v_shelf.user_id not in (select app.my_people()) then
    raise exception 'shelf not found' using errcode = '42501';
  end if;
  new.owner_id := v_shelf.user_id;
  if not exists (select 1 from public.books b where b.id = new.book_id) then
    raise exception 'unknown book' using errcode = '23503';
  end if;
  -- Already there, as far as the friend can see (a private copy on it says nothing).
  if exists (
    select 1 from public.collection_books cb join public.user_books ub on ub.id = cb.user_book_id
    where cb.collection_id = v_shelf.id and not ub.private
      and (ub.book_id = new.book_id or app.book_key(ub.book_id) = app.book_key(new.book_id))
  ) then
    raise exception 'shelf_suggestion_on_shelf' using errcode = 'P0001', hint = 'That book is on the shelf already.';
  end if;
  if (select count(*) from public.shelf_suggestions s
      where s.from_user = new.from_user and s.created_at > now() - interval '1 day') >= 30 then
    raise exception 'shelf_suggestion_rate_limit' using errcode = 'P0001',
      hint = 'You''ve suggested a lot of books today. Try again tomorrow.';
  end if;
  if (select count(*) from public.shelf_suggestions s
      where s.collection_id = v_shelf.id and s.status = 'pending') >= 50 then
    raise exception 'shelf_suggestion_full' using errcode = 'P0001',
      hint = 'This shelf has plenty of suggestions waiting. Try again once some are answered.';
  end if;
  return new;
end;
$$;

create trigger shelf_suggestions_fill before insert or update on public.shelf_suggestions
  for each row execute function app.shelf_suggestions_fill();

create trigger shelf_suggestions_last_active after insert on public.shelf_suggestions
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
  'review_reply', 'friend_review',
  'shelf_reply', 'shelf_suggestion', 'shelf_suggestion_added', 'shelf_copied'
));

-- As before, plus these four.
create or replace function app.notification_category(p_kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind in ('reply', 'review_reply', 'shelf_reply') then 'replies'
    when p_kind = 'friend_review' then 'reviews'
    when p_kind = 'discussion' then 'discussion'
    when p_kind like 'meeting_%' then 'meetings'
    when p_kind in ('friend_request', 'friend_accepted', 'club_invite', 'guestbook',
                    'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached',
                    'shelf_suggestion', 'shelf_suggestion_added', 'shelf_copied')
      or p_kind like 'duel_%' or p_kind like 'buddy_%' or p_kind like 'loan_%' or p_kind like 'file_%' then 'friends'
    when p_kind = 'cheer' then 'cheers'
    when app.is_message_kind(p_kind) then 'messages'
    else 'clubs'
  end;
$$;

-- A reply tells the shelf's owner, and everyone who wrote under it before and may still see
-- it. Unread ones about the same shelf fold into one ("Jo and 2 others replied...").
create function app.notify_shelf_reply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shelf public.collections;
  v_data jsonb;
  v_to uuid;
begin
  if tg_op = 'DELETE' then
    -- A reply taken back: the news of it goes too, unless more has folded into it since.
    delete from public.notifications n
    where n.kind = 'shelf_reply' and n.subject_id = old.collection_id and n.read_at is null
      and n.data ->> 'reply_id' = old.id::text and coalesce((n.data ->> 'count')::int, 1) <= 1;
    return old;
  end if;
  begin
    select * into v_shelf from public.collections c where c.id = new.collection_id;
    v_data := jsonb_build_object(
      'collection_id', new.collection_id,
      'reply_id', new.id,
      'shelf_name', v_shelf.name,
      'owner_id', new.owner_id,
      'owner_name', app.display_name_of(new.owner_id),
      'snippet', left(new.body, 140)
    );
    for v_to in
      select new.owner_id
      union
      select r.author_id from public.shelf_replies r
      where r.collection_id = new.collection_id and r.id <> new.id
        and v_shelf.visibility <> 'private' and app.reader_visible_to(r.author_id, new.owner_id)
    loop
      -- app.notify leaves out the writer themselves and anyone across a block from them.
      perform app.notify(
        v_to, 'shelf_reply', new.author_id, null, new.collection_id,
        v_data || jsonb_build_object('yours', v_to = new.owner_id),
        'shelf_reply:' || new.collection_id
      );
    end loop;
  exception when others then
    raise warning 'shelf reply notification failed: %', sqlerrm;
  end;
  return new;
end;
$$;

create trigger shelf_replies_notify after insert or delete on public.shelf_replies
  for each row execute function app.notify_shelf_reply();

-- A suggestion tells the owner; "yes" tells the friend who made it. "Not this one" tells nobody.
create function app.notify_shelf_suggestion()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shelf public.collections;
  v_title text;
  v_number int;
begin
  if tg_op = 'DELETE' then
    -- Taken back before it was read: its news goes too, unless more has folded into it.
    delete from public.notifications n
    where n.kind = 'shelf_suggestion' and n.subject_id = old.collection_id and n.read_at is null
      and n.data ->> 'suggestion_id' = old.id::text and coalesce((n.data ->> 'count')::int, 1) <= 1;
    return old;
  end if;
  begin
    select * into v_shelf from public.collections c where c.id = new.collection_id;
    select b.title into v_title from public.books b where b.id = new.book_id;
    if tg_op = 'INSERT' then
      perform app.notify(
        new.owner_id, 'shelf_suggestion', new.from_user, null, new.collection_id,
        jsonb_build_object(
          'collection_id', new.collection_id, 'shelf_name', v_shelf.name, 'suggestion_id', new.id,
          'book_id', new.book_id, 'book_title', v_title, 'snippet', new.note
        ),
        'shelf_suggestion:' || new.collection_id
      );
    elsif new.status = 'accepted' and old.status = 'pending' and exists (
      -- Said only when the friend can see it there: an owner who keeps that book private
      -- has it on the shelf for themselves, and the friend hears nothing, as with a no.
      select 1 from public.collection_books cb join public.user_books ub on ub.id = cb.user_book_id
      where cb.collection_id = new.collection_id and not ub.private
        and (ub.book_id = new.book_id or app.book_key(ub.book_id) = app.book_key(new.book_id))
    ) then
      -- Its number, on a numbered shelf: it went on at the end of what friends can see.
      if v_shelf.numbered then
        select count(*) into v_number
        from public.collection_books cb join public.user_books ub on ub.id = cb.user_book_id
        where cb.collection_id = v_shelf.id and not ub.private;
      end if;
      perform app.notify(
        new.from_user, 'shelf_suggestion_added', new.owner_id, null, new.collection_id,
        jsonb_build_object(
          'collection_id', new.collection_id, 'shelf_name', v_shelf.name,
          'book_id', new.book_id, 'book_title', v_title, 'number', v_number
        ),
        null
      );
    end if;
  exception when others then
    raise warning 'shelf suggestion notification failed: %', sqlerrm;
  end;
  return new;
end;
$$;

create trigger shelf_suggestions_notify after insert or update of status or delete on public.shelf_suggestions
  for each row execute function app.notify_shelf_suggestion();

-- A copy tells the owner of the shelf it was made from.
create function app.notify_shelf_copied()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_from public.collections;
begin
  begin
    select * into v_from from public.collections c where c.id = new.copied_from;
    if v_from.id is not null then
      perform app.notify(
        v_from.user_id, 'shelf_copied', new.user_id, null, v_from.id,
        jsonb_build_object('collection_id', v_from.id, 'shelf_name', v_from.name),
        'shelf_copied:' || v_from.id
      );
    end if;
  exception when others then
    raise warning 'shelf copy notification failed: %', sqlerrm;
  end;
  return null;
end;
$$;

create trigger collections_copied_notify after insert on public.collections
  for each row when (new.copied_from is not null)
  execute function app.notify_shelf_copied();

-- ---------------------------------------------------------------------------
-- What the apps read
-- ---------------------------------------------------------------------------

/** A person as a shelf names them, or null across a block from the caller. */
create function app.shelf_person(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url)
  from public.profiles p
  where p.id = p_user and (auth.uid() is null or not app.is_blocked_pair(auth.uid(), p.id));
$$;

revoke execute on function app.shelf_person(uuid) from public, anon, authenticated;

/**
 * A shelf as its page and Activity show it: name, owner, the books in the owner's order (the
 * first p_limit of them, or all), each with its note and the caller's own place in the same
 * book. Checks nothing: callers decide who may ask (app.shelf_role). A private copy is on
 * it for its reader alone. p_people is false for somebody who only has the link: then no
 * "suggested by" and nothing of where a copy came from.
 */
create function app.shelf_json(p_shelf uuid, p_limit int, p_people boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with shelf as (
    select c.* from public.collections c where c.id = p_shelf
  ),
  entries as (
    select cb.user_book_id, cb.note, cb.suggested_by, ub.book_id,
      row_number() over (order by cb.position, cb.added_at desc, cb.user_book_id) as n
    from shelf s
    join public.collection_books cb on cb.collection_id = s.id
    join public.user_books ub on ub.id = cb.user_book_id
    where not ub.private or s.user_id = auth.uid()
  ),
  -- The caller's own copies, to mark each book on somebody else's shelf.
  mine as (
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
      where m.book_id = e.book_id or m.key = app.book_key(e.book_id)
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

revoke execute on function app.shelf_json(uuid, int, boolean) from public, anon, authenticated;

/** The cheers on a shelf and what is under it, for those who may see both. Checks nothing. */
create function app.shelf_social_json(p_shelf uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with said as (
    select r.*
    from public.shelf_replies r
    where r.collection_id = p_shelf
      and not app.is_blocked_pair(auth.uid(), r.author_id)
      and not app.is_blocked_pair(r.owner_id, r.author_id)
  )
  select jsonb_build_object(
    'cheers', coalesce((
      select jsonb_agg(jsonb_build_object('emoji', ch.emoji, 'from_user', ch.from_user))
      from public.cheers ch
      where ch.collection_id = p_shelf and not app.is_blocked_pair(auth.uid(), ch.from_user)
    ), '[]'::jsonb),
    'reply_count', (select count(*) from said),
    'last_reply', (
      select jsonb_build_object('author_id', r.author_id, 'author_name', p.display_name, 'body', r.body, 'created_at', r.created_at)
      from said r join public.profiles p on p.id = r.author_id
      order by r.created_at desc limit 1
    )
  );
$$;

revoke execute on function app.shelf_social_json(uuid) from public, anon, authenticated;

/**
 * A shelf's own page. The owner and whoever may see their library get everything: books,
 * cheers, replies, and the suggestions that are theirs to see. Somebody who only has the
 * address of a shelf set to "anyone with the link" gets its name, description, owner, books
 * and notes, signed in (with their own place in each book) or not. Null when the shelf
 * isn't the caller's to open: gone, "Only me", or across a block, all the same answer.
 */
create function public.shelf_page(p_shelf uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  c public.collections;
  v_role text;
  v_out jsonb;
begin
  select * into c from public.collections where id = p_shelf;
  if c.id is null then
    return null;
  end if;
  v_role := app.shelf_role(c);
  if v_role is null then
    return null;
  end if;
  v_out := app.shelf_json(c.id, null, v_role in ('owner', 'friend')) || jsonb_build_object('viewer', v_role);
  if v_role not in ('owner', 'friend') then
    -- Never when it was shared, nor who else is on it.
    return v_out - 'shared_at';
  end if;
  v_out := v_out || app.shelf_social_json(c.id) || jsonb_build_object(
    -- Friends and clubmates answer and suggest; an open library alone lets you read.
    'can_answer', v_role = 'owner' or c.user_id in (select app.my_people()),
    'replies', coalesce((
      select jsonb_agg(
        jsonb_build_object('id', r.id, 'author', app.shelf_person(r.author_id), 'body', r.body, 'created_at', r.created_at)
        order by r.created_at, r.id
      )
      from public.shelf_replies r
      where r.collection_id = c.id
        and not app.is_blocked_pair(v_me, r.author_id)
        and not app.is_blocked_pair(r.owner_id, r.author_id)
    ), '[]'::jsonb),
    -- Waiting for an answer: all of them for the owner, your own for a friend.
    'suggestions', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', s.id,
          'from', app.shelf_person(s.from_user),
          'book', (select jsonb_build_object('id', b.id, 'title', b.title, 'authors', to_jsonb(b.authors), 'cover_url', public.cover_for(b.id, v_me)) from public.books b where b.id = s.book_id),
          'note', s.note,
          'created_at', s.created_at
        ) order by s.created_at, s.id
      )
      from public.shelf_suggestions s
      where s.collection_id = c.id and s.status = 'pending'
        and (v_role = 'owner' or s.from_user = v_me)
        and not app.is_blocked_pair(s.owner_id, s.from_user)
    ), '[]'::jsonb)
  );
  if v_role = 'owner' then
    v_out := v_out || jsonb_build_object('copies', (
      select jsonb_build_object('count', count(*), 'latest_name', (array_agg(p.display_name order by x.created_at desc))[1])
      from public.collections x join public.profiles p on p.id = x.user_id
      where x.copied_from = c.id and not app.is_blocked_pair(v_me, x.user_id)
    ));
  end if;
  return v_out;
end;
$$;

revoke execute on function public.shelf_page(uuid) from public;
grant execute on function public.shelf_page(uuid) to anon, authenticated;

/**
 * Friends' Activity: the shelves these readers shared lately, newest first, each with its
 * first five books, how many there are, and the cheers and replies on it.
 */
create function public.shelf_feed(p_users uuid[], p_days int default 14, p_limit int default 20)
returns setof jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.shelf_json(c.id, 5, true) || app.shelf_social_json(c.id) || jsonb_build_object('viewer', 'friend')
  from public.collections c
  where c.user_id = any (p_users) and c.user_id <> auth.uid()
    and c.visibility <> 'private'
    and c.shared_at > now() - make_interval(days => least(greatest(p_days, 1), 90))
    and c.user_id in (select app.visible_readers())
    -- With a book on it the caller can see.
    and exists (
      select 1 from public.collection_books cb join public.user_books ub on ub.id = cb.user_book_id
      where cb.collection_id = c.id and not ub.private
    )
  order by c.shared_at desc
  limit least(greatest(p_limit, 1), 100);
$$;

revoke execute on function public.shelf_feed(uuid[], int, int) from public, anon;
grant execute on function public.shelf_feed(uuid[], int, int) to authenticated;

-- ---------------------------------------------------------------------------
-- What friends do with one
-- ---------------------------------------------------------------------------

/**
 * The books of a shelf the caller may open that aren't in their own library (any edition),
 * one row a book, in the shelf's order. Signed in only, and never the caller's own shelf.
 */
create function app.shelf_missing_books(p_shelf uuid)
returns table (book_id uuid, n bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with shelf as (
    select c.* from public.collections c
    where c.id = p_shelf and auth.uid() is not null and app.shelf_role(c) in ('friend', 'link')
  ),
  theirs as (
    select ub.book_id, app.book_key(ub.book_id) as key,
      row_number() over (order by cb.position, cb.added_at desc, cb.user_book_id) as n
    from shelf s
    join public.collection_books cb on cb.collection_id = s.id
    join public.user_books ub on ub.id = cb.user_book_id
    where not ub.private
  ),
  mine as (
    select ub.book_id, app.book_match_key(b.open_library_id, b.title, b.authors) as key
    from public.user_books ub join public.books b on b.id = ub.book_id
    where ub.user_id = auth.uid()
  )
  -- Two editions of one book on the shelf count once.
  select distinct on (coalesce(t.key, t.book_id::text)) t.book_id, t.n
  from theirs t
  where not exists (select 1 from mine m where m.book_id = t.book_id or m.key = t.key)
  order by coalesce(t.key, t.book_id::text), t.n;
$$;

revoke execute on function app.shelf_missing_books(uuid) from public, anon;
grant execute on function app.shelf_missing_books(uuid) to authenticated;

/**
 * "Add 4 to Want to read": puts the shelf's books you don't have on your Want to read, and
 * says how many went on. Runs as the caller, so it only ever writes their own library.
 */
create function public.add_shelf_to_list(p_shelf uuid)
returns int
language sql
set search_path = ''
as $$
  with added as (
    insert into public.user_books (book_id, status, total_pages)
    select m.book_id, 'want_to_read', nullif(b.page_count, 0)
    from app.shelf_missing_books(p_shelf) m join public.books b on b.id = m.book_id
    on conflict (user_id, book_id) do nothing
    returning 1
  )
  select count(*)::int from added;
$$;

revoke execute on function public.add_shelf_to_list(uuid) from public, anon;
grant execute on function public.add_shelf_to_list(uuid) to authenticated;

/**
 * "Save a copy": a shelf of the caller's own with the same name, description, numbering and
 * books in the same order. The books they don't have go on their Want to read first, since a
 * shelf holds its reader's own copies. The notes stay behind: they are the owner's words.
 * The copy remembers where it came from and never changes with the original. Runs as the
 * caller; app.collections_sharing lets copied_from through for this one insert.
 */
create function public.save_shelf_copy(p_shelf uuid)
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
  select v_new, mine.id, min(t.n)
  from jsonb_array_elements(v_page -> 'books') with ordinality as t(entry, n)
  join lateral (
    select ub.id
    from public.user_books ub join public.books b on b.id = ub.book_id
    where ub.user_id = auth.uid()
      and (ub.book_id = (t.entry -> 'book' ->> 'id')::uuid
           or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key((t.entry -> 'book' ->> 'id')::uuid))
    order by (ub.book_id = (t.entry -> 'book' ->> 'id')::uuid) desc
    limit 1
  ) mine on true
  group by mine.id;
  return v_new;
end;
$$;

revoke execute on function public.save_shelf_copy(uuid) from public, anon;
grant execute on function public.save_shelf_copy(uuid) to authenticated;

/**
 * The owner's answer to a suggestion. Yes puts the book at the end of the shelf with the
 * friend's reason as its note and their name on it (on Want to read first when it's new to
 * the owner's library); no only marks it answered. Runs as the caller: the tables' rules keep
 * it to the owner's own shelf and library.
 */
create function public.decide_shelf_suggestion(p_suggestion uuid, p_add boolean)
returns void
language plpgsql
set search_path = ''
as $$
declare
  s public.shelf_suggestions;
  v_copy uuid;
begin
  select * into s from public.shelf_suggestions x
  where x.id = p_suggestion and x.owner_id = auth.uid() and x.status = 'pending';
  if s.id is null then
    raise exception 'suggestion not found' using errcode = '42501';
  end if;
  if p_add then
    select ub.id into v_copy
    from public.user_books ub join public.books b on b.id = ub.book_id
    where ub.user_id = auth.uid()
      and (ub.book_id = s.book_id or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key(s.book_id))
    order by (ub.book_id = s.book_id) desc
    limit 1;
    if v_copy is null then
      insert into public.user_books (book_id, status, total_pages)
      select b.id, 'want_to_read', nullif(b.page_count, 0) from public.books b where b.id = s.book_id
      returning id into v_copy;
    end if;
    insert into public.collection_books (collection_id, user_book_id, position, note, suggested_by)
    values (
      s.collection_id, v_copy,
      coalesce((select max(cb.position) from public.collection_books cb where cb.collection_id = s.collection_id), 0) + 1,
      s.note, s.from_user
    )
    on conflict (collection_id, user_book_id) do nothing;
  end if;
  update public.shelf_suggestions set status = case when p_add then 'accepted' else 'declined' end where id = s.id;
end;
$$;

revoke execute on function public.decide_shelf_suggestion(uuid, boolean) from public, anon;
grant execute on function public.decide_shelf_suggestion(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- A profile's featured shelf
-- ---------------------------------------------------------------------------

-- As before, except that a featured shelf set to "Only me" shows on its reader's own page alone.
create or replace function public.profile_space(p_user uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
      'backdrop_color', v_page.backdrop_color,
      'card_style', coalesce(v_page.card_style, 'match'),
      'card_color', v_page.card_color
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
        and (p_user = v_me or c.visibility <> 'private')
    ) end
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Reports
-- ---------------------------------------------------------------------------

-- As before, plus a shelf and a reply under one: only somebody else's, and only what you may open.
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
  -- Only somebody else's shelf, and one the reporter may open (its name, description and notes).
  if new.subject_type::text = 'shelf' and not exists (
    select 1 from public.collections c
    where c.id = new.subject_id and app.shelf_role(c) in ('friend', 'link')
  ) then
    raise exception 'unknown shelf' using errcode = '23503';
  end if;
  -- Only somebody else's reply, under a shelf the reporter may see.
  if new.subject_type::text = 'shelf_reply' and not exists (
    select 1 from public.shelf_replies r
    join public.collections c on c.id = r.collection_id
    where r.id = new.subject_id and r.author_id <> auth.uid()
      and (r.owner_id = auth.uid() or (c.visibility <> 'private' and app.can_see_reader(r.owner_id)))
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

-- As before, plus a shelf's words (name, description, notes) and a reply's, and whose they are.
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
      when 'shelf_reply' then sr.body
      when 'shelf' then concat_ws(' · ', sh.name, sh.description, (
        select string_agg(cb.note, ' · ' order by cb.position, cb.added_at desc)
        from public.collection_books cb where cb.collection_id = sh.id and cb.note is not null
      ))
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
      when 'shelf_reply' then sr.id is null
      -- Gone, or made "Only me" since.
      when 'shelf' then sh.id is null or sh.visibility = 'private'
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
  left join public.shelf_replies sr on r.subject_type::text = 'shelf_reply' and sr.id = r.subject_id
  left join public.collections sh on r.subject_type::text = 'shelf' and sh.id = r.subject_id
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
    when 'shelf_reply' then sr.author_id
    when 'shelf' then sh.user_id
    when 'message' then msg.author_id
  end
  left join public.profile_pages pp on r.subject_type::text = 'user' and pp.user_id = r.subject_id
  order by (r.status = 'open') desc, r.created_at desc
  limit greatest(1, least(p_limit, 500));
end;
$$;

-- As before, plus "remove" for a reply under a shelf, and for a shelf: it goes back to "Only me"
-- (its books and its reader's library are untouched).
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
    elsif r.subject_type::text = 'shelf_reply' then
      delete from public.shelf_replies where id = r.subject_id;
    elsif r.subject_type::text = 'shelf' then
      update public.collections set visibility = 'private' where id = r.subject_id;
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
