-- Messages: a chat for every club, and private messages between friends. One system for both.
--
-- What decides who reads what:
--   * A club's chat is its members' (while clubs.chat_on). A private one is the two friends',
--     and nobody's while there is a block between them.
--   * Any message can be tied to a book and a place in it. Whoever hasn't got there sees that
--     something is waiting, never the words: the database holds them back, as it does for
--     comments (comments_select) and notes at a spot (friend_notes_select).
--   * A message someone may not read is nobody's to leak another way, so there is one answer,
--     app.message_state(), and every function that hands out words asks it, for the message
--     itself, for the one it replies to and for the preview in the list.
--
-- The tables are not open to the apps: they read and write through the functions here. The one
-- exception is reading what you wrote yourself (the account export).

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

-- Turned off by an admin: nobody reads or writes the chat until it is on again.
alter table public.clubs add column chat_on boolean not null default true;

alter table public.user_settings
  add column messages_from text not null default 'friends',
  add constraint user_settings_messages_from check (messages_from in ('friends', 'nobody'));

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  kind text not null,
  club_id uuid unique references public.clubs (id) on delete cascade,
  -- The two friends, lower id first, so a pair has one conversation whoever wrote first.
  friend_a uuid references public.profiles (id) on delete cascade,
  friend_b uuid references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  last_message_at timestamptz,
  constraint conversations_kind check (
    (kind = 'club' and club_id is not null and friend_a is null and friend_b is null)
    or (kind = 'friends' and club_id is null and friend_a is not null and friend_b is not null and friend_a < friend_b)
  )
);

create unique index conversations_pair on public.conversations (friend_a, friend_b) where kind = 'friends';
create index conversations_friend_b on public.conversations (friend_b) where kind = 'friends';

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  -- 'event' is a line the database writes in a club's chat: a meeting, a vote, a new member.
  kind text not null default 'text',
  body text,
  event jsonb,
  reply_to uuid references public.messages (id) on delete set null,
  -- Tied to a book: covered for whoever hasn't reached `percent` of it.
  book_id uuid references public.books (id) on delete cascade,
  percent numeric(5, 2),
  -- Who covered it, when that wasn't the writer.
  covered_by uuid references public.profiles (id) on delete set null,
  -- Made up by the app for each message it sends, so trying again never sends it twice.
  client_id uuid,
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  deleted_at timestamptz,
  hidden_at timestamptz,
  hidden_by uuid references public.profiles (id) on delete set null,
  constraint messages_kind check (
    (kind = 'text' and event is null and (body is not null or deleted_at is not null))
    or (kind = 'event' and event is not null and body is null and book_id is null)
  ),
  constraint messages_body check (body is null or (char_length(body) between 1 and 2000 and body = btrim(body))),
  constraint messages_place check ((book_id is null) = (percent is null) and (percent is null or percent between 0 and 100))
);

create index messages_conversation on public.messages (conversation_id, created_at desc, id desc);
create index messages_author on public.messages (author_id, created_at desc);
create unique index messages_client_id on public.messages (author_id, client_id) where client_id is not null;
create index messages_reply_to on public.messages (reply_to) where reply_to is not null;
create index messages_book on public.messages (book_id) where book_id is not null;
create index messages_covered_by on public.messages (covered_by) where covered_by is not null;
create index messages_hidden_by on public.messages (hidden_by) where hidden_by is not null;

create table public.message_reactions (
  message_id uuid not null references public.messages (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id, kind),
  -- The same four as on comments (REACTIONS in src/domain/discussion.ts).
  constraint message_reactions_kind check (kind in ('love', 'laugh', 'same', 'wow'))
);
create index message_reactions_user on public.message_reactions (user_id);

-- Each person's own side of a conversation.
create table public.conversation_state (
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  last_read_at timestamptz,
  muted boolean not null default false,
  primary key (conversation_id, user_id)
);
create index conversation_state_user on public.conversation_state (user_id);

-- "Show anyway" on a covered message about a book you don't have.
create table public.message_reveals (
  message_id uuid not null references public.messages (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
create index message_reveals_user on public.message_reveals (user_id);

alter table public.conversations enable row level security;
alter table public.messages enable row level security;
alter table public.message_reactions enable row level security;
alter table public.conversation_state enable row level security;
alter table public.message_reveals enable row level security;

-- What you wrote, and your own marks: for the account export. Everything else goes through
-- the functions below.
create policy messages_select_own on public.messages for select to authenticated
  using (author_id = (select auth.uid()) and kind = 'text');
create policy message_reactions_select_own on public.message_reactions for select to authenticated
  using (user_id = (select auth.uid()));
create policy conversation_state_select_own on public.conversation_state for select to authenticated
  using (user_id = (select auth.uid()));

grant select (id, conversation_id, author_id, kind, body, reply_to, book_id, percent, created_at, edited_at, deleted_at)
  on public.messages to authenticated;
grant select on public.message_reactions, public.conversation_state to authenticated;
grant all on public.conversations, public.messages, public.message_reactions, public.conversation_state, public.message_reveals to service_role;

-- One entry per book: a message names the entry that was kept (20270311000100).
create trigger a_current_book before insert or update of book_id on public.messages
  for each row execute function app.use_current_book();

create trigger messages_last_active after insert on public.messages
  for each statement execute function app.touch_last_active_trigger();

-- ---------------------------------------------------------------------------
-- Who may read and write
-- ---------------------------------------------------------------------------

/** Whether the signed-in person may read this conversation. */
create function app.can_read_conversation(p_conversation uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.conversations c
    where c.id = p_conversation
      and case c.kind
        when 'club' then app.is_club_member(c.club_id) and (select k.chat_on from public.clubs k where k.id = c.club_id)
        else auth.uid() in (c.friend_a, c.friend_b) and not app.is_blocked_pair(c.friend_a, c.friend_b)
      end
  );
$$;

/**
 * Whether the signed-in person may write in it: 'yes', or why not. 'off_me' and 'off_them'
 * are the "Messages from: No one" setting, theirs or the other person's.
 */
create function app.conversation_writing(p_conversation uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when not app.can_read_conversation(c.id) then 'no'
    when c.kind = 'club' then 'yes'
    when not app.are_friends(c.friend_a, c.friend_b) then 'not_friends'
    when exists (select 1 from public.user_settings s where s.user_id = auth.uid() and s.messages_from = 'nobody') then 'off_me'
    when exists (
      select 1 from public.user_settings s
      where s.user_id in (c.friend_a, c.friend_b) and s.user_id <> auth.uid() and s.messages_from = 'nobody'
    ) then 'off_them'
    else 'yes'
  end
  from public.conversations c where c.id = p_conversation;
$$;

/**
 * How far the signed-in person may see in a book: their place (100 once finished, or with that
 * book's spoiler shield off), 0 when it only waits on their list or their club is reading it,
 * and null when they don't have it at all.
 */
create function app.chat_place(p_book uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  with this as (select app.book_key(p_book) as k)
  select max(p.pos) from (
    select case when not ub.spoiler_shield or ub.status = 'finished' then 100 else ub.progress_percent end as pos
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    cross join this
    where ub.user_id = auth.uid()
      and (ub.book_id = p_book or app.book_match_key(b.open_library_id, b.title, b.authors) = this.k)
    union all
    select 0
    from public.club_memberships m
    join public.club_books cb on cb.club_id = m.club_id and cb.status = 'current'
    join public.books b on b.id = cb.book_id
    cross join this
    where m.user_id = auth.uid()
      and (cb.book_id = p_book or app.book_match_key(b.open_library_id, b.title, b.authors) = this.k)
  ) p;
$$;

/**
 * The one answer to "may the signed-in person read this message", for someone who may read
 * its conversation: 'open', 'covered', 'deleted', 'hidden' (taken down by a club admin; the
 * admins still read it) or 'blocked' (never mentioned to them at all). Words go out only for
 * 'open'. `p_place` is app.chat_place(m.book_id), passed in so a page of messages about one
 * book works it out once.
 */
create function app.message_state(m public.messages, p_place numeric)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when app.hidden_by_block(m.author_id, c.club_id) then 'blocked'
    when m.deleted_at is not null then 'deleted'
    when m.hidden_at is not null and (c.club_id is null or not app.is_club_admin(c.club_id)) then 'hidden'
    when m.author_id = auth.uid() or m.book_id is null or m.percent <= p_place then 'open'
    when exists (select 1 from public.message_reveals r where r.message_id = m.id and r.user_id = auth.uid()) then 'open'
    else 'covered'
  end
  from public.conversations c where c.id = m.conversation_id;
$$;

/** A message as the signed-in person may see it, with the one it replies to. Null when it isn't theirs to know about. */
create function app.message_json(m public.messages, p_place numeric)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_state text := app.message_state(m, p_place);
  v_open boolean := v_state = 'open';
  r public.messages;
  v_reply text;
begin
  if v_state is null or v_state = 'blocked' then
    return null;
  end if;
  if m.reply_to is not null and v_state in ('open', 'covered') then
    select * into r from public.messages x where x.id = m.reply_to;
    v_reply := app.message_state(r, case when r.book_id is not null then app.chat_place(r.book_id) end);
  end if;
  return jsonb_build_object(
    'id', m.id,
    'kind', m.kind,
    'state', v_state,
    'created_at', m.created_at,
    'edited_at', case when v_open then m.edited_at end,
    'author', (
      select jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url)
      from public.profiles p where p.id = m.author_id
    ),
    'body', case when v_open then m.body end,
    -- So the app that sent it can swap its own "Sending" copy for this one.
    'client_id', case when m.author_id = auth.uid() then m.client_id end,
    'event', case when v_open then m.event end,
    -- An admin reading what they took down for everyone else.
    'hidden', m.hidden_at is not null,
    'book', case when m.book_id is not null and v_state in ('open', 'covered') then (
      select jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', public.cover_for(b.id, auth.uid()))
      from public.books b where b.id = m.book_id
    ) end,
    'percent', case when v_state in ('open', 'covered') then m.percent end,
    'covered_by_other', m.covered_by is not null and m.covered_by <> m.author_id,
    'can_reveal', v_state = 'covered' and p_place is null,
    'reply', case when v_reply in ('open', 'covered', 'deleted', 'hidden') then jsonb_build_object(
      'id', r.id,
      'state', v_reply,
      'author_name', (select p.display_name from public.profiles p where p.id = r.author_id),
      'body', case when v_reply = 'open' then app.comment_snippet(r.body) end
    ) end,
    'reactions', case when v_open then coalesce((
      select jsonb_agg(jsonb_build_object('kind', x.kind, 'count', x.n, 'mine', x.mine) order by x.first)
      from (
        select mr.kind, count(*) as n, bool_or(mr.user_id = auth.uid()) as mine, min(mr.created_at) as first
        from public.message_reactions mr where mr.message_id = m.id group by mr.kind
      ) x
    ), '[]'::jsonb) else '[]'::jsonb end
  );
end;
$$;

/** One line of the Messages list, for someone who may read the conversation. */
create function app.conversation_json(c public.conversations)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_state public.conversation_state;
  v_since timestamptz;
  v_last jsonb;
  v_unread int;
  m public.messages;
begin
  select * into v_state from public.conversation_state s where s.conversation_id = c.id and s.user_id = auth.uid();
  -- Someone new to a club starts with nothing unread.
  v_since := coalesce(
    v_state.last_read_at,
    (select cm.joined_at from public.club_memberships cm where cm.club_id = c.club_id and cm.user_id = auth.uid()),
    '-infinity'
  );
  -- The newest message this person may know about (a blocked clubmate's is skipped).
  for m in
    select * from public.messages x where x.conversation_id = c.id order by x.created_at desc, x.id desc limit 20
  loop
    v_last := app.message_json(m, case when m.book_id is not null then app.chat_place(m.book_id) end);
    exit when v_last is not null;
  end loop;
  select count(*)::int into v_unread from (
    select 1 from public.messages x
    where x.conversation_id = c.id and x.created_at > v_since and x.author_id <> auth.uid()
      and x.kind = 'text' and x.deleted_at is null and x.hidden_at is null
      and not app.hidden_by_block(x.author_id, c.club_id)
    limit 100
  ) u;
  return jsonb_build_object(
    'id', c.id,
    'kind', c.kind,
    'at', coalesce(c.last_message_at, c.created_at),
    'muted', coalesce(v_state.muted, false),
    'unread', v_unread,
    'writing', app.conversation_writing(c.id),
    'last', v_last,
    'club', case when c.kind = 'club' then (
      select jsonb_build_object(
        'id', k.id, 'name', k.name, 'role', app.club_role_of(k.id),
        'members', (select count(*) from public.club_memberships cm where cm.club_id = k.id),
        'book', (
          select jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', public.cover_for(b.id, auth.uid()), 'club_book_id', cb.id)
          from public.club_books cb join public.books b on b.id = cb.book_id
          where cb.club_id = k.id and cb.status = 'current' order by cb.created_at desc limit 1
        )
      )
      from public.clubs k where k.id = c.club_id
    ) end,
    'friend', case when c.kind = 'friends' then (
      select jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url)
      from public.profiles p where p.id = case when c.friend_a = auth.uid() then c.friend_b else c.friend_a end
    ) end
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------

/**
 * Your conversations, newest first: your clubs' chats, and your friends' once something has
 * been said. Page with the last one's `at`; `p_search` matches a club's or a friend's name.
 */
create function public.my_conversations(p_before timestamptz default null, p_limit int default 30, p_search text default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with wanted as (
    select '%' || replace(replace(replace(nullif(btrim(p_search), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%' as pattern
  ),
  mine as (
    select c.* from public.conversations c
    join public.club_memberships m on m.club_id = c.club_id and m.user_id = auth.uid()
    join public.clubs k on k.id = c.club_id and k.chat_on
    cross join wanted w
    where w.pattern is null or k.name ilike w.pattern
    union all
    select c.* from public.conversations c
    join public.profiles p on p.id = case when c.friend_a = auth.uid() then c.friend_b else c.friend_a end
    cross join wanted w
    where c.kind = 'friends' and auth.uid() in (c.friend_a, c.friend_b)
      and c.last_message_at is not null
      and not app.is_blocked_pair(c.friend_a, c.friend_b)
      and (w.pattern is null or p.display_name ilike w.pattern or p.username::text ilike w.pattern)
  ),
  page as materialized (
    select m.id, coalesce(m.last_message_at, m.created_at) as at from mine m
    where p_before is null or coalesce(m.last_message_at, m.created_at) < p_before
    order by at desc, m.id desc
    limit greatest(1, least(coalesce(p_limit, 30), 100))
  )
  select coalesce(jsonb_agg(app.conversation_json(c) order by page.at desc, page.id desc), '[]'::jsonb)
  from page join public.conversations c on c.id = page.id;
$$;

/**
 * One conversation's header, or null when it isn't yours to read. `books` is what the book
 * button offers, each with your own place: a club's current reads; with a friend, what you are
 * reading and then what you finished last.
 */
create function public.conversation(p_conversation uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.conversation_json(c) || jsonb_build_object('books', coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', public.cover_for(b.id, auth.uid()),
        'percent', coalesce(app.reader_position(auth.uid(), b.id), 0)
      ) order by pick.n
    )
    from (
      select cb.book_id, row_number() over (order by cb.created_at desc) as n
      from public.club_books cb
      where c.kind = 'club' and cb.club_id = c.club_id and cb.status = 'current'
      union all
      (select ub.book_id, row_number() over (order by ub.status = 'reading' desc, ub.updated_at desc) as n
      from public.user_books ub
      where c.kind = 'friends' and ub.user_id = auth.uid() and ub.status in ('reading', 'finished')
      order by n limit 12)
    ) pick
    join public.books b on b.id = pick.book_id
  ), '[]'::jsonb))
  from public.conversations c
  where c.id = p_conversation and app.can_read_conversation(c.id);
$$;

/** A club's chat, for the Chat row on its page: null when it's off or you aren't a member. */
create function public.club_chat(p_club uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.conversation_json(c) from public.conversations c
  where c.club_id = p_club and app.can_read_conversation(c.id);
$$;

/**
 * A page of a conversation, newest first. For the page before it, pass the oldest one's
 * created_at and id.
 */
create function public.chat_messages(p_conversation uuid, p_before timestamptz default null, p_before_id uuid default null, p_limit int default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not app.can_read_conversation(p_conversation) then
    raise exception 'not your conversation' using errcode = '42501';
  end if;
  return (
    with page as materialized (
      select x.* from public.messages x
      where x.conversation_id = p_conversation
        and (p_before is null or (x.created_at, x.id) < (p_before, coalesce(p_before_id, '00000000-0000-0000-0000-000000000000'::uuid)))
      order by x.created_at desc, x.id desc
      limit greatest(1, least(coalesce(p_limit, 50), 100))
    ),
    places as materialized (
      select b.book_id, app.chat_place(b.book_id) as place
      from (select distinct p.book_id from page p where p.book_id is not null) b
    ),
    seen as (
      select x.created_at, x.id, app.message_json(x, pl.place) as message
      from public.messages x
      join page on page.id = x.id
      left join places pl on pl.book_id = x.book_id
    )
    select jsonb_build_object(
      'messages', coalesce(jsonb_agg(s.message order by s.created_at desc, s.id desc) filter (where s.message is not null), '[]'::jsonb),
      -- Where the next page starts, counted before anything is left out, or null at the start.
      'next', (
        select case when count(*) >= greatest(1, least(coalesce(p_limit, 50), 100))
          then (select jsonb_build_object('before', o.created_at, 'before_id', o.id) from page o order by o.created_at, o.id limit 1) end
        from page
      )
    )
    from seen s
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Writing
-- ---------------------------------------------------------------------------

/** The conversation with a friend, made the first time. */
create function public.open_conversation(p_friend uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_id uuid;
begin
  if me is null or p_friend is null or p_friend = me then
    raise exception 'pick a friend' using errcode = '22023';
  end if;
  select c.id into v_id from public.conversations c
  where c.kind = 'friends' and c.friend_a = least(me, p_friend) and c.friend_b = greatest(me, p_friend);
  if v_id is not null and app.can_read_conversation(v_id) then
    return v_id;
  end if;
  if not app.are_friends(me, p_friend) or app.is_blocked_pair(me, p_friend) then
    raise exception 'you can only message friends' using errcode = '42501';
  end if;
  insert into public.conversations (kind, friend_a, friend_b)
  values ('friends', least(me, p_friend), greatest(me, p_friend))
  on conflict (friend_a, friend_b) where kind = 'friends' do update set kind = excluded.kind
  returning id into v_id;
  return v_id;
end;
$$;

/** The message, for changing it: it exists, and the signed-in person may read its conversation. */
create function app.message_for_change(p_message uuid)
returns public.messages
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.messages;
begin
  select * into m from public.messages x where x.id = p_message and x.kind = 'text' for update;
  if m.id is null or not app.can_read_conversation(m.conversation_id)
     or app.message_state(m, 100) in ('blocked', 'deleted') then
    raise exception 'that message is gone' using errcode = 'P0002';
  end if;
  return m;
end;
$$;

create function app.require_open(m public.messages)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if app.message_state(m, case when m.book_id is not null then app.chat_place(m.book_id) end) is distinct from 'open' then
    raise exception 'you have not reached that message yet' using errcode = '42501';
  end if;
end;
$$;

/**
 * Send a message. With a book, it stays covered for whoever hasn't reached `p_percent` of it
 * (your own place when you don't say). Sending the same `p_client_id` again gives back the
 * first message, so an app can safely retry.
 */
create function public.send_message(
  p_conversation uuid,
  p_body text,
  p_client_id uuid,
  p_reply_to uuid default null,
  p_book uuid default null,
  p_percent numeric default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_id uuid;
  v_writing text;
  v_book uuid := p_book;
  v_percent numeric := p_percent;
  r public.messages;
begin
  if me is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_client_id is not null then
    select id into v_id from public.messages where author_id = me and client_id = p_client_id and conversation_id = p_conversation;
    if v_id is not null then
      return v_id;
    end if;
  end if;

  v_writing := app.conversation_writing(p_conversation);
  if v_writing is distinct from 'yes' then
    raise exception '%', case v_writing
      when 'not_friends' then 'you can only message friends'
      when 'off_me' then 'you turned messages off in Settings'
      when 'off_them' then 'they are not taking messages right now'
      else 'not your conversation'
    end using errcode = '42501';
  end if;
  if btrim(coalesce(p_body, '')) = '' then
    raise exception 'write something first' using errcode = '23514';
  end if;
  -- Checked here because the table's own check would copy the start of the words to the server's log.
  if char_length(btrim(p_body)) > 2000 then
    raise exception 'keep it under 2,000 characters' using errcode = '23514';
  end if;

  -- One at a time per person, so the limit below can't be raced past.
  perform pg_advisory_xact_lock(hashtextextended('chat:' || me::text, 0));
  if (select count(*) from public.messages where author_id = me and kind = 'text' and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'you are sending a lot of messages; wait a moment' using errcode = '54000';
  end if;

  if v_book is not null then
    v_percent := coalesce(v_percent, app.reader_position(me, v_book), 0);
  else
    v_percent := null;
  end if;

  if p_reply_to is not null then
    select * into r from public.messages x where x.id = p_reply_to and x.conversation_id = p_conversation and x.kind = 'text';
    if r.id is null then
      raise exception 'that message is gone' using errcode = 'P0002';
    end if;
    perform app.require_open(r);
    -- A reply is never easier to read than what it answers.
    if r.book_id is not null and (v_book is null or app.book_key(v_book) is distinct from app.book_key(r.book_id)) then
      v_book := r.book_id;
      v_percent := r.percent;
    elsif r.book_id is not null and r.percent > v_percent then
      v_percent := r.percent;
    end if;
  end if;

  insert into public.messages (conversation_id, author_id, body, reply_to, book_id, percent, client_id, created_at)
  values (p_conversation, me, btrim(p_body), p_reply_to, v_book, v_percent, p_client_id, clock_timestamp())
  returning id into v_id;
  return v_id;
end;
$$;

create function public.edit_message(p_message uuid, p_body text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.messages := app.message_for_change(p_message);
begin
  if m.author_id <> auth.uid() then
    raise exception 'only the writer can edit a message' using errcode = '42501';
  end if;
  if m.hidden_at is not null then
    raise exception 'a club admin hid that message' using errcode = '42501';
  end if;
  if btrim(coalesce(p_body, '')) = '' then
    raise exception 'write something first' using errcode = '23514';
  end if;
  -- Checked here because the table's own check would copy the start of the words to the server's log.
  if char_length(btrim(p_body)) > 2000 then
    raise exception 'keep it under 2,000 characters' using errcode = '23514';
  end if;
  update public.messages set body = btrim(p_body), edited_at = now() where id = m.id and body is distinct from btrim(p_body);
end;
$$;

/** Take back your message, for everyone. Its words are gone for good. */
create function public.delete_message(p_message uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.messages := app.message_for_change(p_message);
begin
  if m.author_id <> auth.uid() then
    raise exception 'only the writer can delete a message' using errcode = '42501';
  end if;
  update public.messages set body = null, deleted_at = now(), edited_at = null where id = m.id;
  delete from public.message_reactions where message_id = m.id;
end;
$$;

/**
 * Mark an uncovered message as a spoiler for `p_book` (a club's current book when you don't
 * say). It covers up to the writer's place, or yours when theirs isn't one you may know.
 */
create function public.cover_message(p_message uuid, p_book uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  m public.messages := app.message_for_change(p_message);
  v_book uuid := p_book;
  v_percent numeric;
begin
  if m.book_id is not null or m.hidden_at is not null then
    return;
  end if;
  if v_book is null then
    select cb.book_id into v_book
    from public.conversations c join public.club_books cb on cb.club_id = c.club_id and cb.status = 'current'
    where c.id = m.conversation_id order by cb.created_at desc limit 1;
  end if;
  if v_book is null then
    raise exception 'pick the book it is about' using errcode = '22023';
  end if;
  -- Never a way to learn how far someone is in a book they keep to themselves.
  if m.author_id = me then
    v_percent := app.reader_position(me, v_book);
  elsif not exists (
    -- Everyone who will see the cover has to be allowed to know the writer's place.
    select 1 from public.conversations c
    left join public.club_memberships cm on cm.club_id = c.club_id
    where c.id = m.conversation_id
      and coalesce(cm.user_id, me) <> m.author_id
      and not app.reader_visible_to(m.author_id, coalesce(cm.user_id, me))
  ) then
    v_percent := app.shared_position(m.author_id, v_book);
  end if;
  v_percent := coalesce(nullif(v_percent, 0), nullif(app.reader_position(me, v_book), 0), 100);
  update public.messages set book_id = v_book, percent = v_percent, covered_by = me where id = m.id;
end;
$$;

/** Take the cover off: the writer, or a club admin when someone else put it on. */
create function public.uncover_message(p_message uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.messages := app.message_for_change(p_message);
  v_club uuid := (select c.club_id from public.conversations c where c.id = m.conversation_id);
begin
  if m.author_id <> auth.uid()
     and not (m.covered_by is not null and m.covered_by <> m.author_id and v_club is not null and app.is_club_admin(v_club)) then
    raise exception 'only the writer can uncover a message' using errcode = '42501';
  end if;
  update public.messages set book_id = null, percent = null, covered_by = null
  where id = m.id and book_id is not null;
end;
$$;

/** "Show anyway", for a covered message about a book you don't have. */
create function public.reveal_message(p_message uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.messages := app.message_for_change(p_message);
begin
  if m.book_id is null then
    return;
  end if;
  if app.message_state(m, 100) <> 'open' or app.chat_place(m.book_id) is not null then
    raise exception 'you have not reached that message yet' using errcode = '42501';
  end if;
  insert into public.message_reveals (message_id, user_id) values (m.id, auth.uid()) on conflict do nothing;
end;
$$;

create function public.react_to_message(p_message uuid, p_kind text, p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.messages := app.message_for_change(p_message);
begin
  if p_on then
    perform app.require_open(m);
    if app.conversation_writing(m.conversation_id) <> 'yes' then
      raise exception 'you can only message friends' using errcode = '42501';
    end if;
    insert into public.message_reactions (message_id, user_id, kind) values (m.id, auth.uid(), p_kind) on conflict do nothing;
  else
    delete from public.message_reactions where message_id = m.id and user_id = auth.uid() and kind = p_kind;
  end if;
end;
$$;

/** A club admin takes a message down for everyone but the admins, or puts it back. */
create function public.hide_message(p_message uuid, p_hidden boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.messages := app.message_for_change(p_message);
  v_club uuid := (select c.club_id from public.conversations c where c.id = m.conversation_id);
begin
  if v_club is null or not app.is_club_admin(v_club) then
    raise exception 'only club admins can hide messages' using errcode = '42501';
  end if;
  update public.messages set
    hidden_at = case when p_hidden then coalesce(hidden_at, now()) end,
    hidden_by = case when p_hidden then coalesce(hidden_by, auth.uid()) end
  where id = m.id;
end;
$$;

create function public.read_conversation(p_conversation uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not app.can_read_conversation(p_conversation) then
    return;
  end if;
  insert into public.conversation_state (conversation_id, user_id, last_read_at)
  values (p_conversation, auth.uid(), clock_timestamp())
  on conflict (conversation_id, user_id) do update set last_read_at = excluded.last_read_at;
end;
$$;

create function public.mute_conversation(p_conversation uuid, p_muted boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not app.can_read_conversation(p_conversation) then
    raise exception 'not your conversation' using errcode = '42501';
  end if;
  insert into public.conversation_state (conversation_id, user_id, muted)
  values (p_conversation, auth.uid(), coalesce(p_muted, false))
  on conflict (conversation_id, user_id) do update set muted = excluded.muted;
end;
$$;

-- ---------------------------------------------------------------------------
-- A chat for every club, and the lines the club's own news adds to it
-- ---------------------------------------------------------------------------

create function app.messages_touch_conversation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.conversations set last_message_at = greatest(last_message_at, new.created_at) where id = new.conversation_id;
  return null;
end;
$$;
-- A line of club news doesn't move the chat to the top of the list; somebody talking does.
create trigger messages_touch_conversation after insert on public.messages
  for each row when (new.kind = 'text') execute function app.messages_touch_conversation();

create function app.clubs_make_chat()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.conversations (kind, club_id) values ('club', new.id) on conflict do nothing;
  return null;
end;
$$;
create trigger clubs_make_chat after insert on public.clubs
  for each row execute function app.clubs_make_chat();

insert into public.conversations (kind, club_id, created_at) select 'club', c.id, clock_timestamp() from public.clubs c;

/** One quiet line in a club's chat. Never stops what caused it. */
create function app.chat_event(p_club uuid, p_actor uuid, p_event jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_actor is null then
    return;
  end if;
  insert into public.messages (conversation_id, author_id, kind, event, created_at)
  select c.id, p_actor, 'event', p_event, clock_timestamp() from public.conversations c where c.club_id = p_club;
exception when others then
  raise warning 'chat event failed: %', sqlerrm;
end;
$$;

create function app.chat_club_events()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  case tg_table_name
    when 'meetings' then
      perform app.chat_event(new.club_id, coalesce(auth.uid(), new.created_by),
        jsonb_build_object('type', 'meeting', 'meeting_id', new.id, 'title', new.title, 'starts_at', new.starts_at, 'timezone', new.timezone));
    when 'book_rounds' then
      if tg_op = 'INSERT' and new.status = 'nominating' then
        perform app.chat_event(new.club_id, coalesce(auth.uid(), new.created_by), jsonb_build_object('type', 'nominating', 'title', new.title));
      elsif tg_op = 'UPDATE' and old.status = 'nominating' and new.status = 'voting' then
        perform app.chat_event(new.club_id, coalesce(auth.uid(), new.created_by), jsonb_build_object('type', 'voting', 'title', new.title));
      end if;
    when 'polls' then
      perform app.chat_event(new.club_id, coalesce(auth.uid(), new.created_by), jsonb_build_object('type', 'poll', 'title', new.question));
    when 'club_books' then
      perform app.chat_event(new.club_id, coalesce(auth.uid(), new.added_by),
        jsonb_build_object('type', 'book', 'book_id', new.book_id, 'title', (select b.title from public.books b where b.id = new.book_id), 'status', new.status));
    when 'club_memberships' then
      if new.role <> 'owner' then
        perform app.chat_event(new.club_id, new.user_id, jsonb_build_object('type', 'joined'));
      end if;
  end case;
  return null;
end;
$$;

create trigger meetings_chat after insert on public.meetings for each row execute function app.chat_club_events();
create trigger book_rounds_chat after insert or update of status on public.book_rounds for each row execute function app.chat_club_events();
create trigger polls_chat after insert on public.polls for each row execute function app.chat_club_events();
create trigger club_books_chat after insert on public.club_books for each row execute function app.chat_club_events();
create trigger club_memberships_chat after insert on public.club_memberships for each row execute function app.chat_club_events();

-- ---------------------------------------------------------------------------
-- Who may call what
-- ---------------------------------------------------------------------------

do $$
declare
  f regprocedure;
begin
  foreach f in array array[
    'app.can_read_conversation(uuid)', 'app.conversation_writing(uuid)', 'app.chat_place(uuid)',
    'app.message_state(public.messages, numeric)', 'app.message_json(public.messages, numeric)',
    'app.conversation_json(public.conversations)', 'app.message_for_change(uuid)', 'app.require_open(public.messages)',
    'app.messages_touch_conversation()', 'app.clubs_make_chat()', 'app.chat_event(uuid, uuid, jsonb)', 'app.chat_club_events()'
  ]::regprocedure[] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array[
    'public.my_conversations(timestamptz, int, text)', 'public.conversation(uuid)', 'public.club_chat(uuid)',
    'public.chat_messages(uuid, timestamptz, uuid, int)', 'public.open_conversation(uuid)',
    'public.send_message(uuid, text, uuid, uuid, uuid, numeric)', 'public.edit_message(uuid, text)',
    'public.delete_message(uuid)', 'public.cover_message(uuid, uuid)', 'public.uncover_message(uuid)',
    'public.reveal_message(uuid)', 'public.react_to_message(uuid, text, boolean)', 'public.hide_message(uuid, boolean)',
    'public.read_conversation(uuid)', 'public.mute_conversation(uuid, boolean)'
  ]::regprocedure[] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- Joining two entries of one book moves its messages too (20270311000100, plus 'messages')
-- ---------------------------------------------------------------------------

create or replace function app.join_books(p_kept uuid, p_joined uuid, p_reason text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  k public.books;
  j public.books;
  v_join uuid;
  v_moved jsonb := '{}'::jsonb;
  v_rows jsonb;
  v_chapters text[];
  v_pages int;
  t record;
begin
  if p_kept is null or p_joined is null or p_kept = p_joined then
    return false;
  end if;
  perform 1 from public.books where id in (p_kept, p_joined) order by id for update;
  select * into k from public.books where id = p_kept;
  select * into j from public.books where id = p_joined;
  if k.id is null or j.id is null or k.merged_into is not null or j.merged_into is not null then
    return false;
  end if;
  if exists (select 1 from public.user_books a join public.user_books b on b.user_id = a.user_id where a.book_id = k.id and b.book_id = j.id)
     or exists (select 1 from public.club_books a join public.club_books b on b.club_id = a.club_id where a.book_id = k.id and b.book_id = j.id)
     or exists (select 1 from public.round_nominations a join public.round_nominations b on b.round_id = a.round_id where a.book_id = k.id and b.book_id = j.id)
     or exists (select 1 from public.top_books a join public.top_books b on b.user_id = a.user_id where a.book_id = k.id and b.book_id = j.id)
     or exists (
       select 1 from public.friend_notes a join public.friend_notes b
         on b.author_id = a.author_id and b.recipient_id = a.recipient_id and b.kind = a.kind
       where a.kind = 'recommend' and a.book_id = k.id and b.book_id = j.id
     ) then
    return false;
  end if;

  insert into app.book_joins (kept_id, joined_id, reason, kept_before, joined_before)
  values (k.id, j.id, p_reason, to_jsonb(k), to_jsonb(j))
  returning id into v_join;

  perform set_config('app.joining_books', 'on', true);

  -- A copy with no length or cover of its own showed the book's. Keep what its reader saw.
  v_pages := case when j.page_count >= 8 and j.page_count is distinct from k.page_count then j.page_count end;
  for t in
    select * from (values
      ('user_books', 'book_id'), ('progress_events', 'book_id'), ('club_books', 'book_id'),
      ('comments', 'book_id'), ('round_nominations', 'book_id'), ('book_rounds', 'winner_book_id'),
      ('reading_presence', 'book_id'), ('duels', 'book_id'), ('quotes', 'book_id'),
      ('annotations', 'book_id'), ('buddy_reads', 'book_id'), ('friend_notes', 'book_id'),
      ('top_books', 'book_id'), ('profile_pages', 'theme_book_id'), ('messages', 'book_id')
    ) as x(tab, col)
  loop
    execute format('select jsonb_agg(to_jsonb(r)) from public.%I r where r.%I = $1', t.tab, t.col) into v_rows using j.id;
    continue when v_rows is null;
    v_moved := v_moved || jsonb_build_object(t.tab, v_rows);
    if t.tab = 'user_books' then
      update public.user_books ub
      set book_id = k.id,
          cover_url = coalesce(ub.cover_url, case when j.cover_url is distinct from k.cover_url and app.is_open_library_cover(j.cover_url) then j.cover_url end),
          -- One page in all is a catalog mistake, never somebody's edition.
          total_pages = coalesce(case when ub.total_pages < 8 and k.comic_kind is null then null else ub.total_pages end, v_pages)
      where ub.book_id = j.id;
    else
      execute format('update public.%I set %I = $1 where %I = $2', t.tab, t.col, t.col) using k.id, j.id;
    end if;
  end loop;

  -- Chapter lists come over only where the kept entry has none.
  select coalesce(array_agg(distinct c.kind), '{}') into v_chapters
  from public.book_chapters c
  where c.book_id = j.id
    and not exists (select 1 from public.book_chapters x where x.book_id = k.id and x.kind = c.kind);
  update public.book_chapters set book_id = k.id where book_id = j.id and kind = any (v_chapters);

  -- An id the kept entry lacks moves over (each belongs to one row). The rest stay on the
  -- joined row, where they still lead to the kept one.
  update public.books set
    isbn13 = case when k.isbn13 is not null then isbn13 end,
    open_library_id = case when k.open_library_id is not null then open_library_id end,
    google_books_id = case when k.google_books_id is not null then google_books_id end,
    goodreads_id = case when k.goodreads_id is not null then goodreads_id end,
    hardcover_id = case when k.hardcover_id is not null then hardcover_id end,
    audible_asin = case when k.audible_asin is not null then audible_asin end,
    merged_into = k.id
  where id = j.id;
  update public.books set merged_into = k.id where merged_into = j.id;

  update public.books b set
    isbn13 = coalesce(b.isbn13, j.isbn13),
    open_library_id = coalesce(b.open_library_id, j.open_library_id),
    google_books_id = coalesce(b.google_books_id, j.google_books_id),
    goodreads_id = coalesce(b.goodreads_id, j.goodreads_id),
    hardcover_id = coalesce(b.hardcover_id, j.hardcover_id),
    audible_asin = coalesce(b.audible_asin, j.audible_asin),
    subtitle = coalesce(b.subtitle, j.subtitle),
    description = coalesce(b.description, j.description),
    description_source = case when b.description is null then j.description_source else b.description_source end,
    cover_url = coalesce(b.cover_url, j.cover_url),
    published_year = coalesce(b.published_year, j.published_year),
    page_count = case when b.page_count is null or (b.page_count < 8 and b.comic_kind is null) then coalesce(j.page_count, b.page_count) else b.page_count end,
    subjects = case when b.subjects = '{}' then j.subjects else b.subjects end,
    publishers = case when b.publishers = '{}' then j.publishers else b.publishers end,
    series_name = coalesce(b.series_name, j.series_name),
    series_slug = case when b.series_name is null then j.series_slug else b.series_slug end,
    series_position = case when b.series_name is null then j.series_position else b.series_position end,
    series_count = case when b.series_name is null then j.series_count else b.series_count end,
    hardcover_series_id = case when b.series_name is null then j.hardcover_series_id else b.hardcover_series_id end,
    gutenberg_id = coalesce(b.gutenberg_id, j.gutenberg_id),
    standard_ebooks_id = coalesce(b.standard_ebooks_id, j.standard_ebooks_id),
    librivox_id = coalesce(b.librivox_id, j.librivox_id),
    apple_books_id = coalesce(b.apple_books_id, j.apple_books_id),
    text_chapters_source = case when 'text' = any (v_chapters) then j.text_chapters_source else b.text_chapters_source end,
    audio_chapters_source = case when 'audio' = any (v_chapters) then j.audio_chapters_source else b.audio_chapters_source end,
    audio_seconds = case when 'audio' = any (v_chapters) then coalesce(j.audio_seconds, b.audio_seconds) else coalesce(b.audio_seconds, j.audio_seconds) end
  where b.id = k.id;

  update app.book_joins set moved = v_moved, chapters_moved = v_chapters where id = v_join;
  perform set_config('app.joining_books', '', true);
  return true;
end;
$$;
