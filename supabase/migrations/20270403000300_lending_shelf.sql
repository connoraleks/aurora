-- The lending shelf (Connor's ask 2026-12-26: "there is one copy to share, with the purchasing
-- account getting priority").
--
-- Paper books and comics only: this lends the thing on somebody's shelf and never a file. A
-- reader marks a copy as one they'd lend; friends see it and ask; the owner says yes to one
-- person at a time while the others wait in line. The copy is always its owner's: they can ask
-- for it back whenever they like, and then it stays with them until they lend it again.
--
-- Who sees what:
--   * A copy on the lending shelf shows to friends who can see its reader's library, and never
--     when it is private: the same answer every other list of a friend's books gives
--     (app.shared_copies()).
--   * The owner always knows who has their book. Everybody else sees who has it, how far along
--     they are, and who is waiting, only for people whose library they can see, and not when that
--     person keeps the book private; otherwise just that it is out and when it is due.
--   * What a borrower and an owner write to each other (a message, a note) goes to the two of them.
--
-- The tables hold no book: the copy says which, so joining two entries of one book
-- (app.join_books) has nothing to move here.

create table public.lendable_books (
  user_book_id uuid primary key references public.user_books (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- Days until the borrower is reminded; null for "no date".
  remind_days smallint default 28,
  -- For whoever has it: "Signed, please keep the jacket on".
  note text,
  -- Set when the owner asks for it back: it is theirs until they lend it again.
  kept_at timestamptz,
  created_at timestamptz not null default now(),
  constraint lendable_books_remind check (remind_days is null or remind_days in (14, 28)),
  constraint lendable_books_note check (note is null or (char_length(note) between 1 and 140 and note = btrim(note)))
);
create index lendable_books_user on public.lendable_books (user_id);

create table public.book_loans (
  id uuid primary key default gen_random_uuid(),
  -- The owner's copy.
  user_book_id uuid not null references public.user_books (id) on delete cascade,
  owner_id uuid not null references public.profiles (id) on delete cascade,
  borrower_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'asked',
  message text,
  asked_at timestamptz not null default now(),
  -- When the owner said yes, or not now.
  answered_at timestamptz,
  due_on date,
  -- One reminder to the borrower before the day, one word to the owner after it.
  reminded_at timestamptz,
  past_due_told_at timestamptz,
  asked_back_at timestamptz,
  ask_back_note text,
  returned_at timestamptz,
  constraint book_loans_status check (status in ('asked', 'lent', 'returned', 'declined', 'canceled')),
  constraint book_loans_not_self check (owner_id <> borrower_id),
  constraint book_loans_message check (message is null or (char_length(message) between 1 and 200 and message = btrim(message))),
  constraint book_loans_ask_back_note check (ask_back_note is null or (char_length(ask_back_note) between 1 and 200 and ask_back_note = btrim(ask_back_note)))
);
-- One person has it at a time, and nobody waits twice for the same copy.
create unique index book_loans_one_holder on public.book_loans (user_book_id) where status = 'lent';
create unique index book_loans_one_request on public.book_loans (user_book_id, borrower_id) where status in ('asked', 'lent');
create index book_loans_owner on public.book_loans (owner_id, status);
create index book_loans_borrower on public.book_loans (borrower_id, status);
create index book_loans_due on public.book_loans (due_on) where status = 'lent' and due_on is not null;

alter table public.lendable_books enable row level security;
alter table public.book_loans enable row level security;

-- Your own rows, read only: every change goes through the functions below, which check it, tell
-- the other person, and keep one copy with one reader.
create policy lendable_books_select_own on public.lendable_books for select to authenticated
  using (user_id = (select auth.uid()));
create policy book_loans_select_party on public.book_loans for select to authenticated
  using ((select auth.uid()) in (owner_id, borrower_id));

grant select on public.lendable_books, public.book_loans to authenticated;
grant all on public.lendable_books, public.book_loans to service_role;

-- ---------------------------------------------------------------------------
-- Pieces the functions share
-- ---------------------------------------------------------------------------

create function app.lending_person(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url)
  from public.profiles p
  where p.id = p_user and not app.is_blocked_pair(auth.uid(), p_user);
$$;

/** May the caller be told that this reader has, or waits for, this book, and how far they are? */
create function app.lending_shows(p_reader uuid, p_book uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_reader = auth.uid() or (app.can_see_reader(p_reader) and not app.keeps_private(p_reader, p_book));
$$;

/** Forget the bell's unread words about a loan that no longer hold. */
create function app.loan_clear(p_loan uuid, p_kinds text[])
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.notifications where subject_id = p_loan and kind = any (p_kinds) and read_at is null;
$$;

create function app.loan_notify(p_loan public.book_loans, p_to uuid, p_kind text, p_actor uuid, p_data jsonb default '{}')
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform app.notify(p_to, p_kind, p_actor, null, p_loan.id,
    (select jsonb_build_object('book_id', b.id, 'book_title', b.title)
     from public.user_books ub join public.books b on b.id = ub.book_id where ub.id = p_loan.user_book_id)
    || coalesce(p_data, '{}'::jsonb));
exception when others then
  -- A notification that fails never undoes the loan.
  raise warning 'loan notification failed: %', sqlerrm;
end;
$$;

revoke execute on function app.lending_person(uuid) from public, anon, authenticated;
revoke execute on function app.lending_shows(uuid, uuid) from public, anon, authenticated;
revoke execute on function app.loan_clear(uuid, text[]) from public, anon, authenticated;
revoke execute on function app.loan_notify(public.book_loans, uuid, text, uuid, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- The owner
-- ---------------------------------------------------------------------------

/**
 * Put one of your copies on the lending shelf (or change how you lend it), or take it off.
 * Taking it off lets the people waiting go; a friend who has the book keeps their loan until
 * it comes back.
 */
create function public.set_lending(p_user_book uuid, p_on boolean, p_remind_days int default 28, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_loan uuid;
begin
  perform 1 from public.user_books where id = p_user_book and user_id = auth.uid() for update;
  if not found then
    raise exception 'loan_not_yours' using errcode = '42501';
  end if;
  if p_on then
    if exists (select 1 from public.user_books where id = p_user_book and private) then
      raise exception 'loan_private' using errcode = 'P0001', hint = 'A private book can''t be lent. Turn off Private first.';
    end if;
    insert into public.lendable_books (user_book_id, user_id, remind_days, note)
    values (p_user_book, auth.uid(), p_remind_days, nullif(btrim(coalesce(p_note, '')), ''))
    on conflict (user_book_id) do update set remind_days = excluded.remind_days, note = excluded.note;
    return;
  end if;
  delete from public.lendable_books where user_book_id = p_user_book;
  for v_loan in
    update public.book_loans set status = 'canceled', answered_at = now()
    where user_book_id = p_user_book and status = 'asked' returning id
  loop
    perform app.loan_clear(v_loan, array['loan_request']);
  end loop;
end;
$$;

/** You asked for it back and are done with it: friends can ask for it again. */
create function public.ready_to_lend(p_user_book uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.lendable_books set kept_at = null where user_book_id = p_user_book and user_id = auth.uid();
$$;

/** Hand it to someone who asked, or tell them not now. */
create function public.answer_loan_request(p_loan uuid, p_lend boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_loan public.book_loans;
  v_book uuid;
  v_days int;
begin
  -- The copy first, so two yeses at once can't both win.
  perform 1 from public.user_books ub join public.book_loans l on l.user_book_id = ub.id
  where l.id = p_loan and l.owner_id = auth.uid() for update of ub;
  select * into v_loan from public.book_loans where id = p_loan and owner_id = auth.uid() and status = 'asked' for update;
  if not found then
    raise exception 'loan_no_request' using errcode = 'P0001', hint = 'That request is no longer open.';
  end if;
  if not p_lend then
    update public.book_loans set status = 'declined', answered_at = now() where id = p_loan;
    perform app.loan_clear(p_loan, array['loan_request']);
    return;
  end if;
  if exists (select 1 from public.book_loans where user_book_id = v_loan.user_book_id and status = 'lent') then
    raise exception 'loan_out' using errcode = 'P0001', hint = 'Someone has it now. Mark it as back first.';
  end if;
  update public.lendable_books set kept_at = null where user_book_id = v_loan.user_book_id returning remind_days into v_days;
  update public.book_loans
  set status = 'lent', answered_at = now(), due_on = current_date + v_days
  where id = p_loan returning * into v_loan;
  perform app.loan_clear(p_loan, array['loan_request']);

  -- It goes in the borrower's library, unless they track the book already (any edition).
  select book_id into v_book from public.user_books where id = v_loan.user_book_id;
  if app.reader_position(v_loan.borrower_id, v_book) is null then
    insert into public.user_books (user_id, book_id, status, format)
    values (v_loan.borrower_id, v_book, 'want_to_read', 'physical')
    on conflict (user_id, book_id) do nothing;
  end if;
  perform app.loan_notify(v_loan, v_loan.borrower_id, 'loan_lent', auth.uid(), jsonb_build_object('due_on', v_loan.due_on));
end;
$$;

/** The owner comes first: ask for the book back at any time. It goes to nobody else after this. */
create function public.ask_for_book_back(p_loan uuid, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_loan public.book_loans;
begin
  update public.book_loans
  set asked_back_at = now(), ask_back_note = nullif(btrim(coalesce(p_note, '')), '')
  where id = p_loan and owner_id = auth.uid() and status = 'lent' and asked_back_at is null
  returning * into v_loan;
  if not found then
    raise exception 'loan_not_out' using errcode = 'P0001', hint = 'You''ve already asked, or it''s back.';
  end if;
  update public.lendable_books set kept_at = now() where user_book_id = v_loan.user_book_id;
  perform app.loan_clear(p_loan, array['loan_due']);
  perform app.loan_notify(v_loan, v_loan.borrower_id, 'loan_asked_back', auth.uid(), jsonb_build_object('snippet', v_loan.ask_back_note));
end;
$$;

-- ---------------------------------------------------------------------------
-- The borrower
-- ---------------------------------------------------------------------------

/** Ask a friend for a copy they lend. When someone has it, this is your place in line. */
create function public.ask_to_borrow(p_user_book uuid, p_message text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_loan public.book_loans;
begin
  select ub.user_id into v_owner
  from app.shared_copies() ub
  join public.lendable_books l on l.user_book_id = ub.id
  where ub.id = p_user_book and app.are_friends(auth.uid(), ub.user_id);
  if v_owner is null then
    raise exception 'loan_not_lending' using errcode = '42501', hint = 'That book isn''t on the lending shelf any more.';
  end if;
  if exists (select 1 from public.book_loans where user_book_id = p_user_book and borrower_id = auth.uid() and status in ('asked', 'lent')) then
    raise exception 'loan_already_asked' using errcode = 'P0001', hint = 'You''ve already asked for this one.';
  end if;
  if exists (select 1 from public.book_loans where user_book_id = p_user_book and borrower_id = auth.uid()
             and status = 'declined' and answered_at > now() - interval '14 days') then
    raise exception 'loan_not_now' using errcode = 'P0001', hint = 'They said not right now. Try again in a couple of weeks.';
  end if;
  if (select count(*) from public.book_loans where borrower_id = auth.uid() and status = 'asked') >= 20 then
    raise exception 'loan_limit' using errcode = 'P0001', hint = 'You can wait for 20 books at once.';
  end if;
  insert into public.book_loans (user_book_id, owner_id, borrower_id, message)
  values (p_user_book, v_owner, auth.uid(), nullif(btrim(coalesce(p_message, '')), ''))
  returning * into v_loan;
  perform app.loan_notify(v_loan, v_owner, 'loan_request', auth.uid(), jsonb_build_object('snippet', v_loan.message));
  return v_loan.id;
end;
$$;

/** Take back your request, or leave the waitlist. */
create function public.cancel_loan_request(p_loan uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.book_loans set status = 'canceled', answered_at = now()
  where id = p_loan and borrower_id = auth.uid() and status = 'asked';
  if found then
    perform app.loan_clear(p_loan, array['loan_request']);
  end if;
end;
$$;

/** Two more weeks, once the day is near. The owner is told, and can still ask for it back. */
create function public.keep_loan_longer(p_loan uuid)
returns date
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_loan public.book_loans;
begin
  update public.book_loans
  set due_on = greatest(due_on, current_date) + 14, reminded_at = null, past_due_told_at = null
  where id = p_loan and borrower_id = auth.uid() and status = 'lent'
    and asked_back_at is null and due_on <= current_date + 7
  returning * into v_loan;
  if not found then
    raise exception 'loan_no_more_time' using errcode = 'P0001', hint = 'You can ask for more time in the last week, unless its owner needs it back.';
  end if;
  perform app.loan_clear(p_loan, array['loan_due', 'loan_past_due']);
  perform app.loan_notify(v_loan, v_loan.owner_id, 'loan_more_time', auth.uid(), jsonb_build_object('due_on', v_loan.due_on));
  return v_loan.due_on;
end;
$$;

/** The book is back with its owner. Either of them can say so. */
create function public.return_loan(p_loan uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_loan public.book_loans;
begin
  update public.book_loans set status = 'returned', returned_at = now()
  where id = p_loan and auth.uid() in (owner_id, borrower_id) and status = 'lent'
  returning * into v_loan;
  if not found then
    raise exception 'loan_not_out' using errcode = 'P0001', hint = 'That one is already back.';
  end if;
  perform app.loan_clear(p_loan, array['loan_lent', 'loan_due', 'loan_past_due', 'loan_asked_back', 'loan_more_time']);
  if auth.uid() = v_loan.borrower_id then
    perform app.loan_notify(v_loan, v_loan.owner_id, 'loan_returned', auth.uid(), jsonb_build_object(
      -- Who's next, unless the owner asked for it back: then it is theirs for now.
      'next_name', case when v_loan.asked_back_at is null then (
        select app.display_name_of(l.borrower_id) from public.book_loans l
        where l.user_book_id = v_loan.user_book_id and l.status = 'asked' order by l.asked_at limit 1) end));
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- What the screens read
-- ---------------------------------------------------------------------------

/** Your own copies on the lending shelf, or out with a friend: who has each, and who waits. */
create function public.my_lending(p_book uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_book_id', ub.id,
    'book', jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', public.cover_for(b.id, auth.uid())),
    'on', l.user_book_id is not null,
    'remind_days', l.remind_days,
    'note', l.note,
    'kept', l.kept_at is not null,
    'loan', case when o.id is not null then jsonb_build_object(
      'id', o.id, 'person', app.lending_person(o.borrower_id), 'lent_at', o.answered_at, 'due_on', o.due_on,
      'asked_back', o.asked_back_at is not null,
      'percent', case when app.lending_shows(o.borrower_id, b.id) then app.reader_position(o.borrower_id, b.id) end) end,
    'waiting', coalesce((
      select jsonb_agg(jsonb_build_object('id', w.id, 'person', app.lending_person(w.borrower_id), 'asked_at', w.asked_at, 'message', w.message) order by w.asked_at)
      from public.book_loans w where w.user_book_id = ub.id and w.status = 'asked'), '[]'::jsonb)
  ) order by b.title), '[]'::jsonb)
  from public.user_books ub
  join public.books b on b.id = ub.book_id
  left join public.lendable_books l on l.user_book_id = ub.id
  left join public.book_loans o on o.user_book_id = ub.id and o.status = 'lent'
  where ub.user_id = auth.uid() and (l.user_book_id is not null or o.id is not null)
    and (p_book is null or ub.book_id = p_book);
$$;

/** Friends' books you have, and the ones you've asked for or wait for. */
create function public.my_borrowing()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', o.id,
    'status', o.status,
    'user_book_id', o.user_book_id,
    'owner', app.lending_person(o.owner_id),
    'book', jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', public.cover_for(b.id, auth.uid())),
    -- Your own entry for it, in whichever edition you track.
    'my_book_id', (select m.book_id from public.user_books m join public.books mb on mb.id = m.book_id
      where m.user_id = auth.uid() and (m.book_id = b.id or app.book_match_key(mb.open_library_id, mb.title, mb.authors) = app.book_key(b.id))
      order by (m.book_id = b.id) desc limit 1),
    'asked_at', o.asked_at,
    'lent_at', case when o.status = 'lent' then o.answered_at end,
    'due_on', o.due_on,
    'asked_back', o.asked_back_at is not null,
    'ask_back_note', o.ask_back_note,
    'note', case when o.status = 'lent' then l.note end,
    'place', case when o.status = 'asked' then (
      select count(*)::int from public.book_loans w
      where w.user_book_id = o.user_book_id and w.status = 'asked' and (w.asked_at, w.id) <= (o.asked_at, o.id)) end,
    'out', exists (select 1 from public.book_loans h where h.user_book_id = o.user_book_id and h.status = 'lent')
  ) order by (o.status = 'lent') desc, o.due_on nulls last, o.asked_at), '[]'::jsonb)
  from public.book_loans o
  join public.user_books ub on ub.id = o.user_book_id
  join public.books b on b.id = ub.book_id
  left join public.lendable_books l on l.user_book_id = o.user_book_id
  where o.borrower_id = auth.uid() and o.status in ('asked', 'lent') and not app.is_blocked_pair(o.owner_id, o.borrower_id);
$$;

/** What your friends would lend you: all of it, or only copies of one book (any edition). */
create function public.friends_lending(p_book uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_book_id', ub.id,
    'owner', app.lending_person(ub.user_id),
    'book', jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'comic', b.comic_kind is not null,
      'cover_url', public.cover_for(b.id, ub.user_id)),
    'state', case when o.id is not null then 'out' when l.kept_at is not null then 'kept' else 'home' end,
    'remind_days', l.remind_days,
    'due_on', o.due_on,
    'with_me', coalesce(o.borrower_id = auth.uid(), false),
    'holder', case when o.id is not null and app.lending_shows(o.borrower_id, b.id) then app.lending_person(o.borrower_id) end,
    'percent', case when o.id is not null and app.lending_shows(o.borrower_id, b.id) then app.reader_position(o.borrower_id, b.id) end,
    'waiting', coalesce((
      select jsonb_agg(jsonb_build_object(
        'person', case when app.lending_shows(w.borrower_id, b.id) then app.lending_person(w.borrower_id) end,
        'me', w.borrower_id = auth.uid(), 'asked_at', w.asked_at) order by w.asked_at, w.id)
      from public.book_loans w where w.user_book_id = ub.id and w.status = 'asked'), '[]'::jsonb),
    'my_request', (select w.id from public.book_loans w where w.user_book_id = ub.id and w.status = 'asked' and w.borrower_id = auth.uid()),
    'not_now', exists (select 1 from public.book_loans w where w.user_book_id = ub.id and w.borrower_id = auth.uid()
      and w.status = 'declined' and w.answered_at > now() - interval '14 days')
  ) order by b.title, ub.id), '[]'::jsonb)
  from app.shared_copies() ub
  join public.lendable_books l on l.user_book_id = ub.id
  join public.books b on b.id = ub.book_id
  left join public.book_loans o on o.user_book_id = ub.id and o.status = 'lent'
  where app.are_friends(auth.uid(), ub.user_id)
    and (p_book is null or b.id = p_book or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key(p_book));
$$;

/**
 * Books anyone in the US may copy, with a free edition we know the address of. Standard Ebooks
 * and LibriVox only take books out of copyright in the US; Project Gutenberg also has a few
 * whose owners allowed it, so its number alone doesn't list a book here. Yours first. Sending
 * one is a recommendation: the friend gets the free edition from its own site, and nothing
 * leaves your library.
 */
create function public.free_to_share(p_limit int default 12)
returns table (id uuid, title text, authors text[], cover_url text, ebook boolean, audiobook boolean, mine boolean)
language sql
stable
set search_path = ''
as $$
  select b.id, b.title, b.authors, public.shown_cover(b),
    b.standard_ebooks_id is not null or b.gutenberg_id is not null, b.librivox_id is not null,
    m.mine
  from public.books b
  cross join lateral (select exists (select 1 from public.user_books ub where ub.book_id = b.id and ub.user_id = auth.uid()) as mine) m
  where b.merged_into is null and b.comic_kind is null
    and (b.standard_ebooks_id is not null or b.librivox_id is not null)
  order by m.mine desc, b.title
  limit least(greatest(coalesce(p_limit, 12), 1), 50);
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'set_lending(uuid, boolean, int, text)', 'ready_to_lend(uuid)', 'answer_loan_request(uuid, boolean)',
    'ask_for_book_back(uuid, text)', 'ask_to_borrow(uuid, text)', 'cancel_loan_request(uuid)',
    'keep_loan_longer(uuid)', 'return_loan(uuid)', 'my_lending(uuid)', 'my_borrowing()',
    'friends_lending(uuid)', 'free_to_share(int)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- When something else ends it
-- ---------------------------------------------------------------------------

/** A book made private leaves the lending shelf, and nobody waits for it any more. */
create function app.user_books_stop_lending()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_loan uuid;
begin
  delete from public.lendable_books where user_book_id = new.id;
  for v_loan in
    update public.book_loans set status = 'canceled', answered_at = now()
    where user_book_id = new.id and status = 'asked' returning id
  loop
    perform app.loan_clear(v_loan, array['loan_request']);
  end loop;
  return null;
end;
$$;
create trigger user_books_stop_lending after update of private on public.user_books
  for each row when (new.private and not old.private) execute function app.user_books_stop_lending();

/** Friends no more (a block ends a friendship too): requests between them close. A book that is out stays on both lists until it's back. */
create function app.friendships_end_loan_requests()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_loan uuid;
begin
  for v_loan in
    update public.book_loans set status = 'canceled', answered_at = now()
    where status = 'asked' and owner_id in (old.requester_id, old.addressee_id) and borrower_id in (old.requester_id, old.addressee_id)
    returning id
  loop
    perform app.loan_clear(v_loan, array['loan_request']);
  end loop;
  return null;
end;
$$;
create trigger friendships_end_loan_requests after delete on public.friendships
  for each row execute function app.friendships_end_loan_requests();

/** The copy left its owner's library, or an account went: nothing unread still points at the loan. */
create function app.book_loans_forget()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.notifications where subject_id = old.id and kind like 'loan\_%' and read_at is null;
  return null;
end;
$$;
create trigger book_loans_forget after delete on public.book_loans
  for each row execute function app.book_loans_forget();

create trigger book_loans_last_active after insert on public.book_loans
  for each statement execute function app.touch_last_active_trigger();

-- ---------------------------------------------------------------------------
-- Reminders: once to the borrower two days before, once to the owner the day after
-- ---------------------------------------------------------------------------

create function public.queue_loan_reminders()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_loan public.book_loans;
  v_count int := 0;
begin
  for v_loan in
    update public.book_loans set reminded_at = now()
    where status = 'lent' and asked_back_at is null and reminded_at is null
      and due_on between current_date and current_date + 2
    returning *
  loop
    perform app.loan_notify(v_loan, v_loan.borrower_id, 'loan_due', v_loan.owner_id, jsonb_build_object('due_on', v_loan.due_on));
    v_count := v_count + 1;
  end loop;
  for v_loan in
    update public.book_loans set past_due_told_at = now()
    where status = 'lent' and asked_back_at is null and past_due_told_at is null and due_on < current_date
    returning *
  loop
    perform app.loan_notify(v_loan, v_loan.owner_id, 'loan_past_due', v_loan.borrower_id, jsonb_build_object('due_on', v_loan.due_on));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
revoke execute on function public.queue_loan_reminders() from public, anon, authenticated;
grant execute on function public.queue_loan_reminders() to service_role;

do $$
begin
  perform cron.schedule('aurora-loan-reminders', '0 14 * * *', 'select public.queue_loan_reminders()');
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;

-- ---------------------------------------------------------------------------
-- Notifications: seven new kinds, all in the "Friends and invites" settings group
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
  'loan_request', 'loan_lent', 'loan_asked_back', 'loan_due', 'loan_past_due', 'loan_more_time', 'loan_returned'
));

-- As before, plus the lending kinds.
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
      or p_kind like 'duel_%' or p_kind like 'buddy_%' or p_kind like 'loan_%' then 'friends'
    when p_kind = 'cheer' then 'cheers'
    when app.is_message_kind(p_kind) then 'messages'
    else 'clubs'
  end;
$$;

-- As before: asking to borrow can be undone and done again, so it joins the kinds that notify one
-- person at most 3 times a day.
create or replace function app.notify(p_user uuid, p_kind text, p_actor uuid, p_club uuid, p_subject uuid, p_data jsonb, p_group text DEFAULT NULL::text)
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
  if p_actor is not null and p_kind in ('friend_request', 'club_invite', 'duel_challenge', 'guestbook', 'recommendation', 'buddy_invite', 'loan_request') then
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
