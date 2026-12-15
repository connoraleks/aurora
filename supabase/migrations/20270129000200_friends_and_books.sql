-- Friends and books (thread "Build MySpace-style profiles", batch 2, 2026-12-15).
-- Three small ways for friends to reach each other through a book, outside a club:
--
--   * RECOMMEND a book to a friend, with an optional line about why. It lands in their
--     notifications and a "From friends" list; adding the book tells the friend who sent it.
--   * LEAVE A NOTE AT A SPOT: "wait until you get here". The friend is told a note is
--     waiting in that book, but its words are withheld by the database until their own
--     progress reaches the spot (any edition, any format), the same hard lock as club
--     discussion and quotes. Reaching it notifies them.
--   * BUDDY READS: two to six friends read one book together. Joining is the consent to
--     show the others your progress in that one book, whatever your shelf privacy; buddies
--     can leave each other notes at a spot even when they aren't friends with each other.
--
-- Ground rules as everywhere: friends only, never across a block, no public counts, no
-- book files. The words are user content, so notes can be reported ('friend_note') and the
-- apps run them through the profanity filter.

-- ---------------------------------------------------------------------------
-- Where a reader is in a book
-- ---------------------------------------------------------------------------

/** How far p_user has read p_book (any edition of it): 0-100, or null if not on their shelf. */
create function app.reader_position(p_user uuid, p_book uuid)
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
    and (ub.book_id = p_book or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key(p_book));
$$;

revoke execute on function app.reader_position(uuid, uuid) from public, anon;
grant execute on function app.reader_position(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Buddy reads
-- ---------------------------------------------------------------------------

create table public.buddy_reads (
  id uuid primary key default gen_random_uuid(),
  book_id uuid not null references public.books (id) on delete cascade,
  created_by uuid references public.profiles (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  -- Set when the last reader leaves.
  ended_at timestamptz
);

create table public.buddy_read_members (
  buddy_read_id uuid not null references public.buddy_reads (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'invited',
  invited_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  primary key (buddy_read_id, user_id),
  constraint buddy_read_members_status check (status in ('invited', 'joined', 'declined', 'left'))
);

create index buddy_read_members_user on public.buddy_read_members (user_id, status);

/** Is the signed-in reader invited to, or part of, this buddy read? */
create function app.in_buddy_read(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.buddy_read_members m
    where m.buddy_read_id = p_id and m.user_id = auth.uid() and m.status in ('invited', 'joined')
  );
$$;

/** Are both readers part of one running buddy read of this book (any edition)? */
create function app.shares_buddy_read(a uuid, b uuid, p_book uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.buddy_reads br
    join public.buddy_read_members ma on ma.buddy_read_id = br.id and ma.user_id = a and ma.status = 'joined'
    join public.buddy_read_members mb on mb.buddy_read_id = br.id and mb.user_id = b and mb.status = 'joined'
    where br.ended_at is null
      and (br.book_id = p_book or app.book_key(br.book_id) = app.book_key(p_book))
  );
$$;

revoke execute on function app.in_buddy_read(uuid) from public, anon;
revoke execute on function app.shares_buddy_read(uuid, uuid, uuid) from public, anon;
grant execute on function app.in_buddy_read(uuid) to authenticated;
grant execute on function app.shares_buddy_read(uuid, uuid, uuid) to authenticated;

alter table public.buddy_reads enable row level security;
alter table public.buddy_read_members enable row level security;

-- Read-only to the people in it; every change goes through the functions below.
create policy buddy_reads_select on public.buddy_reads for select to authenticated
  using (app.in_buddy_read(id));
create policy buddy_read_members_select on public.buddy_read_members for select to authenticated
  using (app.in_buddy_read(buddy_read_id) and not app.is_blocked_pair(auth.uid(), user_id));

grant select on public.buddy_reads, public.buddy_read_members to authenticated;
grant all on public.buddy_reads, public.buddy_read_members to service_role;

/** Invite friends into a buddy read the caller has joined. Six readers at most. */
create function app.buddy_invite(p_id uuid, p_friends uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_friend uuid;
  v_book public.books;
begin
  select b.* into v_book from public.buddy_reads br join public.books b on b.id = br.book_id where br.id = p_id;
  for v_friend in select distinct f from unnest(coalesce(p_friends, '{}')) f where f is not null and f <> auth.uid() loop
    if not app.are_friends(auth.uid(), v_friend) or app.is_blocked_pair(auth.uid(), v_friend) then
      raise exception 'not_friends' using errcode = '42501', hint = 'You can only invite friends.';
    end if;
    if (select count(*) from public.buddy_read_members m
        where m.buddy_read_id = p_id and m.status in ('invited', 'joined') and m.user_id <> v_friend) >= 6 then
      raise exception 'buddy_read_full' using errcode = 'P0001', hint = 'A buddy read holds six readers.';
    end if;
    insert into public.buddy_read_members (buddy_read_id, user_id, status, invited_by)
    values (p_id, v_friend, 'invited', auth.uid())
    on conflict (buddy_read_id, user_id) do update
      set status = 'invited', invited_by = auth.uid(), created_at = now(), responded_at = null
      where public.buddy_read_members.status in ('declined', 'left');
    if found then
      begin
        perform app.notify(
          v_friend, 'buddy_invite', auth.uid(), null, p_id,
          jsonb_build_object('book_id', v_book.id, 'book_title', v_book.title), null
        );
      exception when others then
        raise warning 'buddy invite notification failed: %', sqlerrm;
      end;
    end if;
  end loop;
end;
$$;

revoke execute on function app.buddy_invite(uuid, uuid[]) from public, anon, authenticated;

/** Start reading a book with up to five friends. Returns the buddy read's id. */
create function public.start_buddy_read(p_book uuid, p_friends uuid[])
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if coalesce(array_length(p_friends, 1), 0) = 0 then
    raise exception 'buddy_read_alone' using errcode = 'P0001', hint = 'Pick at least one friend.';
  end if;
  if not exists (select 1 from public.books where id = p_book) then
    raise exception 'unknown book' using errcode = '23503';
  end if;
  if (select count(*) from public.buddy_read_members m
      join public.buddy_reads br on br.id = m.buddy_read_id
      where m.user_id = auth.uid() and m.status = 'joined' and br.ended_at is null) >= 10 then
    raise exception 'buddy_read_limit' using errcode = 'P0001', hint = 'You can be in ten buddy reads at once.';
  end if;
  insert into public.buddy_reads (book_id, created_by) values (p_book, auth.uid()) returning id into v_id;
  insert into public.buddy_read_members (buddy_read_id, user_id, status, responded_at)
  values (v_id, auth.uid(), 'joined', now());
  perform app.buddy_invite(v_id, p_friends);
  return v_id;
end;
$$;

/** Bring more friends into a buddy read you're part of. */
create function public.invite_to_buddy_read(p_id uuid, p_friends uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.buddy_read_members m
    join public.buddy_reads br on br.id = m.buddy_read_id
    where m.buddy_read_id = p_id and m.user_id = auth.uid() and m.status = 'joined' and br.ended_at is null
  ) then
    raise exception 'not in that buddy read' using errcode = '42501';
  end if;
  perform app.buddy_invite(p_id, p_friends);
end;
$$;

/** Accept or decline an invitation. Joining tells the readers already in it. */
create function public.answer_buddy_read(p_id uuid, p_join boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_book public.books;
  v_member uuid;
begin
  update public.buddy_read_members
  set status = case when p_join then 'joined' else 'declined' end, responded_at = now()
  where buddy_read_id = p_id and user_id = auth.uid() and status = 'invited'
    and exists (select 1 from public.buddy_reads br where br.id = p_id and br.ended_at is null);
  if not found then
    raise exception 'no invitation' using errcode = '42501';
  end if;
  -- Either way the invitation is answered.
  update public.notifications set read_at = coalesce(read_at, now())
  where user_id = auth.uid() and kind = 'buddy_invite' and subject_id = p_id;
  if not p_join then
    return;
  end if;
  select b.* into v_book from public.buddy_reads br join public.books b on b.id = br.book_id where br.id = p_id;
  for v_member in
    select m.user_id from public.buddy_read_members m
    where m.buddy_read_id = p_id and m.status = 'joined' and m.user_id <> auth.uid()
  loop
    begin
      perform app.notify(
        v_member, 'buddy_joined', auth.uid(), null, p_id,
        jsonb_build_object('book_id', v_book.id, 'book_title', v_book.title), 'buddy_joined:' || p_id::text
      );
    exception when others then
      raise warning 'buddy joined notification failed: %', sqlerrm;
    end;
  end loop;
end;
$$;

/** Step out of a buddy read (or turn down an invitation). It ends when nobody is left. */
create function public.leave_buddy_read(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.buddy_read_members
  set status = case when status = 'invited' then 'declined' else 'left' end, responded_at = now()
  where buddy_read_id = p_id and user_id = auth.uid() and status in ('invited', 'joined');
  if not found then
    raise exception 'not in that buddy read' using errcode = '42501';
  end if;
  update public.notifications set read_at = coalesce(read_at, now())
  where user_id = auth.uid() and kind = 'buddy_invite' and subject_id = p_id;
  update public.buddy_reads br set ended_at = now()
  where br.id = p_id and br.ended_at is null
    and not exists (
      select 1 from public.buddy_read_members m where m.buddy_read_id = p_id and m.status = 'joined'
    );
end;
$$;

/**
 * One buddy read as the caller may see it: the book, who is in it and, between readers who
 * have both joined, how far each has read. Null when the caller isn't invited or in it.
 */
create function app.buddy_read_json(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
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
$$;

revoke execute on function app.buddy_read_json(uuid) from public, anon, authenticated;

create function public.buddy_read(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.buddy_read_json(p_id);
$$;

/** The caller's running buddy reads and open invitations, newest first. */
create function public.my_buddy_reads()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(app.buddy_read_json(br.id) order by (m.status = 'invited') desc, br.created_at desc), '[]'::jsonb)
  from public.buddy_read_members m
  join public.buddy_reads br on br.id = m.buddy_read_id
  where m.user_id = auth.uid() and m.status in ('invited', 'joined') and br.ended_at is null;
$$;

revoke execute on function public.start_buddy_read(uuid, uuid[]) from public, anon;
revoke execute on function public.invite_to_buddy_read(uuid, uuid[]) from public, anon;
revoke execute on function public.answer_buddy_read(uuid, boolean) from public, anon;
revoke execute on function public.leave_buddy_read(uuid) from public, anon;
revoke execute on function public.buddy_read(uuid) from public, anon;
revoke execute on function public.my_buddy_reads() from public, anon;
grant execute on function public.start_buddy_read(uuid, uuid[]) to authenticated;
grant execute on function public.invite_to_buddy_read(uuid, uuid[]) to authenticated;
grant execute on function public.answer_buddy_read(uuid, boolean) to authenticated;
grant execute on function public.leave_buddy_read(uuid) to authenticated;
grant execute on function public.buddy_read(uuid) to authenticated;
grant execute on function public.my_buddy_reads() to authenticated;

-- ---------------------------------------------------------------------------
-- Notes between friends about a book: recommendations and notes at a spot
-- ---------------------------------------------------------------------------

create table public.friend_notes (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  recipient_id uuid not null references public.profiles (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  -- 'recommend': "you should read this". 'spot': a note waiting at a place in the book.
  kind text not null,
  -- Where a spot note waits, as a percent of the book. This is what the lock compares.
  percent numeric(5, 2),
  body text,
  created_at timestamptz not null default now(),
  -- Spot notes: when the recipient's own progress got there.
  reached_at timestamptz,
  -- Recommendations: 'added' once it is in the recipient's library, or 'dismissed'.
  outcome text,
  constraint friend_notes_kind check (kind in ('recommend', 'spot')),
  constraint friend_notes_not_self check (author_id <> recipient_id),
  constraint friend_notes_body_length check (body is null or (char_length(body) between 1 and 280 and body = btrim(body))),
  constraint friend_notes_spot check (kind <> 'spot' or (percent is not null and percent between 0 and 100 and body is not null)),
  constraint friend_notes_recommend check (kind <> 'recommend' or (percent is null and reached_at is null)),
  constraint friend_notes_outcome check (outcome is null or (kind = 'recommend' and outcome in ('added', 'dismissed')))
);

-- One recommendation of a book per pair of friends.
create unique index friend_notes_one_recommendation on public.friend_notes (author_id, recipient_id, book_id)
  where kind = 'recommend';
create index friend_notes_recipient on public.friend_notes (recipient_id, created_at desc);
create index friend_notes_author on public.friend_notes (author_id, created_at desc);

alter table public.friend_notes enable row level security;

-- The author always sees what they sent. The recipient sees a recommendation at once, and a
-- note at a spot only when they are there: reached_at (stamped as their progress passes
-- it) or their place right now (which also honors "spoiler shield off"). Until then the row
-- is withheld, so the words never reach their device; waiting_notes() tells them only that
-- something is waiting. Nothing is seen across a block.
create policy friend_notes_select on public.friend_notes for select to authenticated
  using (
    author_id = auth.uid()
    or (
      recipient_id = auth.uid()
      and not app.is_blocked_pair(author_id, recipient_id)
      and (
        kind = 'recommend'
        or reached_at is not null
        or percent <= coalesce((select p.pos from app.my_book_positions() p where p.k = app.book_key(book_id)), -1)
      )
    )
  );
-- To a friend, or to someone you're in a buddy read of this book with.
create policy friend_notes_insert on public.friend_notes for insert to authenticated
  with check (
    author_id = auth.uid()
    and recipient_id <> auth.uid()
    and not app.is_blocked_pair(auth.uid(), recipient_id)
    and (app.are_friends(auth.uid(), recipient_id) or app.shares_buddy_read(auth.uid(), recipient_id, book_id))
  );
-- Take back what you sent; clear away what you were sent.
create policy friend_notes_delete on public.friend_notes for delete to authenticated
  using (author_id = auth.uid() or recipient_id = auth.uid());

grant select, insert, delete on public.friend_notes to authenticated;
grant all on public.friend_notes to service_role;

create function app.friend_notes_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.author_id := auth.uid();
  new.created_at := now();
  new.body := nullif(btrim(coalesce(new.body, '')), '');
  new.outcome := null;
  new.reached_at := null;
  if new.kind = 'spot' and new.percent <= coalesce(app.reader_position(new.recipient_id, new.book_id), -1) then
    -- They are already past it: it is readable right away.
    new.reached_at := now();
  end if;
  -- Already on their shelf: nothing to "add" later.
  if new.kind = 'recommend' and app.reader_position(new.recipient_id, new.book_id) is not null then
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
$$;

create trigger friend_notes_fill before insert on public.friend_notes
  for each row execute function app.friend_notes_fill();

create function app.notify_friend_notes()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_title text;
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
    elsif new.reached_at is not null then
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
  exception when others then
    raise warning 'friend note notification failed: %', sqlerrm;
  end;
  return new;
end;
$$;

create trigger friend_notes_notify after insert or delete on public.friend_notes
  for each row execute function app.notify_friend_notes();

/**
 * As a reader's place in a book moves: notes waiting at or before it open (and say so), and
 * a recommendation of a book that just landed on their shelf tells the friend who sent it.
 * Never lets a notification problem stop the progress being saved.
 */
create function app.friend_notes_on_progress()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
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
    for n in
      update public.friend_notes f set reached_at = now()
      where f.recipient_id = new.user_id and f.kind = 'spot' and f.reached_at is null and f.percent <= v_pos
        and (f.book_id = new.book_id or app.book_key(f.book_id) = v_key)
      returning f.id, f.author_id, f.body
    loop
      delete from public.notifications where kind = 'spot_note' and subject_id = n.id and read_at is null;
      perform app.notify(
        new.user_id, 'spot_note_reached', n.author_id, null, n.id,
        jsonb_build_object('book_id', new.book_id, 'book_title', v_title, 'snippet', left(n.body, 140)), null
      );
    end loop;
    if tg_op = 'INSERT' then
      for n in
        update public.friend_notes f set outcome = 'added'
        where f.recipient_id = new.user_id and f.kind = 'recommend' and f.outcome is null
          and (f.book_id = new.book_id or app.book_key(f.book_id) = v_key)
        returning f.id, f.author_id
      loop
        perform app.notify(
          n.author_id, 'recommendation_added', new.user_id, null, n.id,
          jsonb_build_object('book_id', new.book_id, 'book_title', v_title), null
        );
      end loop;
    end if;
  exception when others then
    raise warning 'friend notes on progress failed: %', sqlerrm;
  end;
  return new;
end;
$$;

create trigger user_books_friend_notes after insert or update of progress_percent, status on public.user_books
  for each row execute function app.friend_notes_on_progress();

/** "Not for me": the recipient puts a recommendation away. The friend isn't told. */
create function public.dismiss_recommendation(p_note uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.friend_notes set outcome = 'dismissed'
  where id = p_note and recipient_id = auth.uid() and kind = 'recommend' and outcome is null;
  update public.notifications set read_at = coalesce(read_at, now())
  where user_id = auth.uid() and kind = 'recommendation' and subject_id = p_note;
$$;

/**
 * Notes waiting for the caller further on (optionally in one book, any edition): who left
 * each one, in which book and where. Never the words: those stay behind friend_notes_select
 * until the caller's own progress gets there.
 */
create function public.waiting_notes(p_book uuid default null)
returns table (
  id uuid,
  created_at timestamptz,
  percent numeric,
  book_id uuid,
  book_title text,
  book_authors text[],
  book_cover_url text,
  author_id uuid,
  author_username text,
  author_display_name text,
  author_avatar_url text
)
language sql
stable
security definer
set search_path = ''
as $$
  select f.id, f.created_at, f.percent, b.id, b.title, b.authors, b.cover_url,
    p.id, p.username::text, p.display_name, p.avatar_url
  from public.friend_notes f
  join public.books b on b.id = f.book_id
  join public.profiles p on p.id = f.author_id
  where f.recipient_id = auth.uid() and f.kind = 'spot' and f.reached_at is null
    and not app.is_blocked_pair(f.author_id, f.recipient_id)
    and f.percent > coalesce((select mp.pos from app.my_book_positions() mp where mp.k = app.book_key(f.book_id)), -1)
    and (p_book is null or f.book_id = p_book or app.book_key(f.book_id) = app.book_key(p_book))
  order by f.created_at desc
  limit 200;
$$;

revoke execute on function public.dismiss_recommendation(uuid) from public, anon;
revoke execute on function public.waiting_notes(uuid) from public, anon;
grant execute on function public.dismiss_recommendation(uuid) to authenticated;
grant execute on function public.waiting_notes(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Notifications: six new kinds, all in the "Friends and invites" settings group
-- ---------------------------------------------------------------------------

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report',
  'club_invite',
  'duel_challenge', 'duel_accepted', 'duel_result',
  'club_quest',
  'feedback',
  'guestbook',
  'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached',
  'buddy_invite', 'buddy_joined'
));

create or replace function app.notification_category(p_kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind = 'reply' then 'replies'
    when p_kind = 'discussion' then 'discussion'
    when p_kind like 'meeting_%' then 'meetings'
    when p_kind in ('friend_request', 'friend_accepted', 'club_invite', 'guestbook',
                    'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached')
      or p_kind like 'duel_%' or p_kind like 'buddy_%' then 'friends'
    when p_kind = 'cheer' then 'cheers'
    else 'clubs'
  end;
$$;

-- Recommendations and buddy invitations can be sent, taken back and sent again, so they
-- join the kinds that notify one person at most 3 times a day (the rest is unchanged).
create or replace function app.notify(
  p_user uuid,
  p_kind text,
  p_actor uuid,
  p_club uuid,
  p_subject uuid,
  p_data jsonb,
  p_group text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_data jsonb := coalesce(p_data, '{}'::jsonb);
begin
  if p_user is null or p_user = p_actor then
    return;
  end if;
  if p_actor is not null and app.is_blocked_pair(p_user, p_actor) then
    return;
  end if;
  -- Things one person can undo and send again (a friend request, a club invite, a duel, a
  -- guestbook note) notify the same person at most 3 times a day each. Counted in a log
  -- that undoing doesn't erase.
  if p_actor is not null and p_kind in ('friend_request', 'club_invite', 'duel_challenge', 'guestbook', 'recommendation', 'buddy_invite') then
    delete from app.notify_log
    where user_id = p_user and actor_id = p_actor and kind = p_kind and at < now() - interval '1 day';
    if (select count(*) from app.notify_log where user_id = p_user and actor_id = p_actor and kind = p_kind) >= 3 then
      return;
    end if;
    insert into app.notify_log (user_id, actor_id, kind) values (p_user, p_actor, p_kind);
  end if;
  if p_actor is not null then
    v_data := v_data || jsonb_build_object('actor_name', app.display_name_of(p_actor));
  end if;
  v_data := v_data || jsonb_build_object(
    'count', 1,
    'actor_ids', case when p_actor is null then '[]'::jsonb else jsonb_build_array(p_actor::text) end
  );

  insert into public.notifications as n (user_id, kind, actor_id, club_id, subject_id, group_key, data)
  values (p_user, p_kind, p_actor, p_club, p_subject, p_group, v_data)
  on conflict (user_id, group_key) where read_at is null and group_key is not null
  do update set
    actor_id = excluded.actor_id,
    subject_id = excluded.subject_id,
    updated_at = now(),
    data = n.data || excluded.data || jsonb_build_object(
      'count', coalesce((n.data ->> 'count')::int, 1) + 1,
      'actor_ids', case
        when p_actor is null or coalesce(n.data -> 'actor_ids', '[]'::jsonb) ? p_actor::text
          then coalesce(n.data -> 'actor_ids', '[]'::jsonb)
        else coalesce(n.data -> 'actor_ids', '[]'::jsonb) || jsonb_build_array(p_actor::text)
      end
    );
end;
$$;

-- ---------------------------------------------------------------------------
-- Reports: a note a friend sent you goes to the operators
-- ---------------------------------------------------------------------------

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
  new.club_id := case new.subject_type
    when 'comment' then (select club_id from public.comments where id = new.subject_id)
    when 'meeting' then (select club_id from public.meetings where id = new.subject_id)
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
  -- You can only report what you can see.
  if new.club_id is not null and not app.is_club_member(new.club_id) then
    raise exception 'not a member of that club' using errcode = '42501';
  end if;
  return new;
end;
$$;

create or replace function public.operator_reports(p_limit int default 100)
returns table (
  id uuid,
  subject_type text,
  subject_id uuid,
  reason text,
  details text,
  status text,
  resolution_note text,
  created_at timestamptz,
  reporter_name text,
  club_id uuid,
  club_name text,
  target_user_id uuid,
  target_name text,
  target_username text,
  content text,
  content_gone boolean
)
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
    end,
    case r.subject_type::text
      when 'comment' then c.id is null or c.deleted_at is not null
      when 'meeting' then m.id is null
      when 'club' then cl.id is null
      when 'user' then t.id is null
      when 'quote' then qt.id is null
      when 'guestbook' then gb.id is null
      when 'friend_note' then fn.id is null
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
  left join public.profiles t on t.id = case r.subject_type::text
    when 'user' then r.subject_id
    when 'comment' then c.author_id
    when 'meeting' then m.created_by
    when 'club' then cl.created_by
    when 'quote' then qt.user_id
    when 'guestbook' then gb.author_id
    when 'friend_note' then fn.author_id
  end
  left join public.profile_pages pp on r.subject_type::text = 'user' and pp.user_id = r.subject_id
  order by (r.status = 'open') desc, r.created_at desc
  limit greatest(1, least(p_limit, 500));
end;
$$;

/** Close a report. As before; `remove` now also takes down a reported friend note. */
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
