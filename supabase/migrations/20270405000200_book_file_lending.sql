-- Lending book files inside a club, from a member's own iCloud.
--
-- A member shares a book from the iPhone app, which puts a copy of it in their iCloud, in pieces, and
-- makes Apple's own share of it (a CKShare). They say which club may borrow it and how many copies
-- they own. A clubmate who opens one reads it straight from there, a few pieces at a time: nothing
-- is kept on their phone.
--
-- What is here: who shares which book with which club, how many copies, who has one open, and the
-- address of Apple's share. What is never here: a book file, a file's name, or anything about a
-- member's books they haven't shared. The address is told only to somebody who gets a copy. It opens
-- nothing without this app, and it stops working when the owner stops sharing.
--
-- The copies (Connor's rules, 2026-12-27):
--   * A copy is in use while somebody has the book open, and free the moment they close it. An open
--     book says so every few seconds; after a minute of silence it counts as closed, and the phone
--     closes it by the same clock.
--   * The owner always gets in. When every copy is in use, whoever opened one last is closed.
--   * Saving a book to read offline takes the owner's yes, each time: 1, 3 or 7 days. That copy is
--     out until its days are over or the phone says the file is gone, for its owner too, because a
--     phone with no signal can't be told to close it. The phone locks and deletes it by itself.
--   * One count for each member's file, however many clubs it is shared with.
--   * It is shared for as long as its owner is in the club and has the book in their library.
--
-- The switches (app.book_lending, app.book_lending_clubs): off everywhere, on for chosen clubs, or
-- on for every club, which is how it starts (Connor's choice, 2026-12-27). Turning it off closes
-- every borrowed book, and phones delete the ones they have offline the next time they are online.
-- No app update is needed.

-- ---------------------------------------------------------------------------
-- The switches

create table app.book_lending (
  only_row boolean primary key default true check (only_row),
  is_on boolean not null default true,
  every_club boolean not null default true,
  changed_at timestamptz not null default now()
);
insert into app.book_lending default values;

create table app.book_lending_clubs (
  club_id uuid primary key references public.clubs (id) on delete cascade,
  created_at timestamptz not null default now()
);
revoke all on app.book_lending, app.book_lending_clubs from public, anon, authenticated;

create function app.club_may_lend(p_club uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from app.book_lending s
    where s.is_on and (s.every_club or exists (select 1 from app.book_lending_clubs c where c.club_id = p_club))
  );
$$;
revoke execute on function app.club_may_lend(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- What is shared, and who has it

create table public.shared_files (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles (id) on delete cascade,
  -- What the owner's app calls it in their iCloud. It says nothing about the book.
  cloud_key uuid not null unique,
  -- Apple's address for the share.
  cloud_url text not null constraint shared_files_cloud_url check (cloud_url ~ '^https://([a-z0-9-]+\.)*icloud\.com(\.cn)?/[^[:space:]]{8,}$' and char_length(cloud_url) <= 500),
  book_id uuid not null references public.books (id) on delete cascade,
  format text not null constraint shared_files_format check (format in ('ebook', 'comic', 'audiobook')),
  copies smallint not null default 1 constraint shared_files_copies check (copies between 1 and 10),
  created_at timestamptz not null default now(),
  -- One count for each book, so nobody lends the same copy twice under two files.
  unique (owner_id, book_id, format)
);
create index shared_files_book_idx on public.shared_files (book_id);

create table public.shared_file_clubs (
  file_id uuid not null references public.shared_files (id) on delete cascade,
  club_id uuid not null references public.clubs (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (file_id, club_id)
);
create index shared_file_clubs_club_idx on public.shared_file_clubs (club_id);

-- Who has a copy now: its owner, or a clubmate. One row each, gone when they close the book.
create table public.file_readers (
  file_id uuid not null references public.shared_files (id) on delete cascade,
  reader_id uuid not null references public.profiles (id) on delete cascade,
  -- Which of their devices: an id the app makes up, which says nothing about it.
  phone uuid not null,
  opened_at timestamptz not null default now(),
  -- An open book says so every few seconds. One that has gone quiet is closed.
  seen_at timestamptz not null default now(),
  -- Saved on that device until then, with its owner's yes.
  offline_until timestamptz,
  -- Its owner opened it (it closes at once), or wants an offline one back (when the phone hears).
  wanted_at timestamptz,
  primary key (file_id, reader_id)
);
create index file_readers_reader_idx on public.file_readers (reader_id);

-- "Can I borrow this for 3 days?"
create table public.file_requests (
  id uuid primary key default gen_random_uuid(),
  file_id uuid not null references public.shared_files (id) on delete cascade,
  reader_id uuid not null references public.profiles (id) on delete cascade,
  days smallint not null constraint file_requests_days check (days in (1, 3, 7)),
  status text not null default 'asked' constraint file_requests_status check (status in ('asked', 'allowed', 'declined')),
  asked_at timestamptz not null default now(),
  answered_at timestamptz,
  unique (file_id, reader_id)
);
create index file_requests_reader_idx on public.file_requests (reader_id);

-- Everything is read and written through the functions below. The policies are for "Download my
-- data": each side sees its own.
alter table public.shared_files enable row level security;
alter table public.shared_file_clubs enable row level security;
alter table public.file_readers enable row level security;
alter table public.file_requests enable row level security;
revoke all on public.shared_files, public.shared_file_clubs, public.file_readers, public.file_requests from anon, authenticated;
grant all on public.shared_files, public.shared_file_clubs, public.file_readers, public.file_requests to service_role;
grant select (id, owner_id, cloud_key, book_id, format, copies, created_at) on public.shared_files to authenticated;
grant select on public.file_readers, public.file_requests to authenticated;
create policy shared_files_select on public.shared_files for select to authenticated using (owner_id = (select auth.uid()));
create policy file_readers_select on public.file_readers for select to authenticated using (reader_id = (select auth.uid()));
create policy file_requests_select on public.file_requests for select to authenticated using (reader_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Rules used by the rest

create function app.in_club(p_club uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select exists (select 1 from public.club_memberships m where m.club_id = p_club and m.user_id = p_user); $$;

-- A club may see somebody's shared file: lending is on for it, they are still in it, and it is
-- still shared there. A copy they keep private, or a viewer they blocked, hides it.
create function app.file_offered(p_file uuid, p_club uuid, p_viewer uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.shared_files f
    join public.shared_file_clubs fc on fc.file_id = f.id and fc.club_id = p_club
    where f.id = p_file
      and app.club_may_lend(p_club)
      and app.in_club(p_club, f.owner_id)
      and app.in_club(p_club, p_viewer)
      and not app.is_blocked_pair(f.owner_id, p_viewer)
      and not app.keeps_private(f.owner_id, f.book_id)
  );
$$;

-- Through any of their clubs.
create function app.file_offered(p_file uuid, p_viewer uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.shared_file_clubs fc where fc.file_id = p_file and app.file_offered(p_file, fc.club_id, p_viewer));
$$;

-- This row is a copy in use.
create function app.has_copy(r public.file_readers)
returns boolean
language sql
stable
set search_path = ''
as $$
  select case when r.offline_until is not null then r.offline_until > now()
    else r.wanted_at is null and r.seen_at > now() - interval '1 minute' end;
$$;

create function app.copies_free(p_file uuid)
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(0, f.copies - (select count(*)::int from public.file_readers r where r.file_id = f.id and app.has_copy(r)))
  from public.shared_files f where f.id = p_file;
$$;

-- Who has a copy: a club sees that one is out, like a book gone from a shelf. Whose hands it is in is
-- told only to those who may see that person's reading, as everywhere else: their library, what they
-- are reading now, and a book they keep private. Its owner also knows who has it with their own yes.
create function app.who_has_it(p_file uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'user_id', case when x.named then x.reader_id end, 'name', case when x.named then x.display_name end,
      'offline_until', x.offline_until, 'wanted', x.wanted_at is not null) order by x.opened_at), '[]')
  from (
    select r.*, p.display_name,
      r.reader_id = auth.uid()
        or (r.offline_until is not null and f.owner_id = auth.uid() and not app.is_blocked_pair(auth.uid(), r.reader_id))
        or (app.can_see_reader(r.reader_id) and (r.offline_until is not null or app.shows_reading_now(r.reader_id))
          and not app.keeps_private(r.reader_id, f.book_id)) as named
    from public.file_readers r
    join public.shared_files f on f.id = r.file_id
    join public.profiles p on p.id = r.reader_id
    where r.file_id = p_file and app.has_copy(r)
  ) x;
$$;

-- The reader may have what is on their phone: still offered, and its owner didn't ask for it back.
create function app.may_keep(r public.file_readers)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select app.has_copy(r) and r.wanted_at is null and app.file_offered(r.file_id, r.reader_id); $$;

-- A question waits for its answer; a yes is good for a week, and a no is said for a day.
create function app.still_stands(q public.file_requests)
returns boolean
language sql
stable
set search_path = ''
as $$
  select case q.status when 'asked' then true when 'allowed' then q.answered_at > now() - interval '7 days'
    else q.answered_at > now() - interval '1 day' end;
$$;

create function app.who_asked(p_file uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'user_id', q.reader_id, 'name', p.display_name, 'days', q.days, 'asked_at', q.asked_at)
    order by q.asked_at), '[]')
  from public.file_requests q join public.profiles p on p.id = q.reader_id
  where q.file_id = p_file and q.status = 'asked' and app.file_offered(q.file_id, q.reader_id);
$$;

revoke execute on function app.in_club(uuid, uuid), app.file_offered(uuid, uuid, uuid),
  app.file_offered(uuid, uuid), app.has_copy(public.file_readers), app.copies_free(uuid), app.who_has_it(uuid), app.may_keep(public.file_readers),
  app.still_stands(public.file_requests), app.who_asked(uuid)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Sharing

-- Once the copy is in the owner's iCloud. Shared again, the newer copy is the one that counts, and their
-- app deletes the older one.
create function public.share_book_file(p_club uuid, p_key uuid, p_url text, p_book uuid, p_format text, p_copies int)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_book uuid := app.current_book(p_book);
  v_id uuid;
begin
  if not (app.club_may_lend(p_club) and app.in_club(p_club, auth.uid())) then
    raise exception 'lending_is_off' using errcode = '42501';
  end if;
  if not exists (select 1 from public.user_books ub where ub.user_id = auth.uid() and ub.book_id = v_book) then
    raise exception 'not_in_library' using errcode = 'P0001';
  end if;
  if app.keeps_private(auth.uid(), v_book) then
    raise exception 'book_is_private' using errcode = 'P0001';
  end if;
  insert into public.shared_files (owner_id, cloud_key, cloud_url, book_id, format, copies)
  values (auth.uid(), p_key, p_url, v_book, p_format, p_copies)
  on conflict (owner_id, book_id, format) do update
    set cloud_key = excluded.cloud_key, cloud_url = excluded.cloud_url, copies = excluded.copies
  returning id into v_id;
  insert into public.shared_file_clubs (file_id, club_id) values (v_id, p_club) on conflict do nothing;
  return v_id;
end;
$$;

create function public.set_shared_copies(p_file uuid, p_copies int)
returns void
language sql
volatile
security definer
set search_path = ''
as $$ update public.shared_files set copies = p_copies where id = p_file and owner_id = auth.uid(); $$;

-- Anyone reading it through that club is closed. Whoever shares a book takes it back, from one club or
-- from all of them at once, and a club's admins may from theirs.
create function public.stop_sharing_file(p_file uuid, p_club uuid default null)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  delete from public.shared_file_clubs fc
  using public.shared_files f
  where fc.file_id = p_file and (p_club is null or fc.club_id = p_club) and f.id = fc.file_id
    and (f.owner_id = auth.uid() or (fc.club_id = p_club and app.is_club_admin(p_club)));
$$;

-- What the caller shares, for Settings: also what a club can't open right now, which no club's page
-- shows them. 'private' and 'off' say why.
create function public.my_shared_books()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', f.id, 'title', b.title, 'format', f.format, 'copies', f.copies, 'clubs', c.clubs,
      'paused', case when app.keeps_private(f.owner_id, f.book_id) then 'private' when not c.is_on then 'off' end)
    order by b.title, f.format), '[]')
  from public.shared_files f
  join public.books b on b.id = f.book_id
  cross join lateral (
    select jsonb_agg(cl.name order by cl.name) as clubs, bool_or(app.club_may_lend(cl.id)) as is_on
    from public.shared_file_clubs fc join public.clubs cl on cl.id = fc.club_id
    where fc.file_id = f.id
  ) c
  where f.owner_id = auth.uid() and c.clubs is not null;
$$;

-- A share never outlives its owner's place in the club, however that ended, or the book's in their
-- library. Coming back doesn't share it again.
create function app.shares_end_with_membership()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.shared_file_clubs fc using public.shared_files f
  where f.id = fc.file_id and f.owner_id = old.user_id and fc.club_id = old.club_id;
  return null;
end;
$$;
create trigger club_memberships_end_shares after delete on public.club_memberships
  for each row execute function app.shares_end_with_membership();

create function app.shares_end_with_book()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.shared_file_clubs fc using public.shared_files f
  where f.id = fc.file_id and f.owner_id = old.user_id and f.book_id = old.book_id;
  return null;
end;
$$;
create trigger user_books_end_shares after delete on public.user_books
  for each row execute function app.shares_end_with_book();

-- Their entry can move to another book: two catalog entries became one, or an import had matched the
-- wrong one. What they share goes with it, or ends if they already have a file under that book.
create function app.shares_follow_book()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.shared_files f set book_id = new.book_id
  where f.owner_id = new.user_id and f.book_id = old.book_id
    and not exists (select 1 from public.shared_files k where k.owner_id = f.owner_id and k.format = f.format and k.book_id = new.book_id);
  delete from public.shared_file_clubs fc using public.shared_files f
  where f.id = fc.file_id and f.owner_id = new.user_id and f.book_id = old.book_id;
  return null;
end;
$$;
create trigger user_books_move_shares after update of book_id on public.user_books
  for each row when (new.book_id is distinct from old.book_id)
  execute function app.shares_follow_book();

-- What was asked, or said yes to, ends with it for whoever has no other club to borrow it through.
create function app.requests_end_with_share()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  with gone as (
    delete from public.file_requests q
    where q.file_id = old.file_id
      and not exists (select 1 from public.shared_file_clubs fc where fc.file_id = q.file_id and app.in_club(fc.club_id, q.reader_id))
    returning id)
  delete from public.notifications n using gone where n.subject_id = gone.id and n.kind = 'file_request' and n.read_at is null;
  return null;
end;
$$;
create trigger shared_file_clubs_end_requests after delete on public.shared_file_clubs
  for each row execute function app.requests_end_with_share();

-- ---------------------------------------------------------------------------
-- Opening one

-- What a club's library shows: whether it lends at all, and each book with its copies and who has
-- one. Only its owner sees who asked to take it offline.
create function public.club_book_files(p_club uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'can_lend', app.club_may_lend(p_club) and app.in_club(p_club, auth.uid()),
    'files', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', f.id,
        'format', f.format,
        'copies', f.copies,
        'free', app.copies_free(f.id),
        'owner_id', f.owner_id,
        'shared_at', fc.created_at,
        'readers', app.who_has_it(f.id),
        'my_request', (select jsonb_build_object('days', q.days, 'status', q.status, 'asked_at', q.asked_at)
                       from public.file_requests q where q.file_id = f.id and q.reader_id = auth.uid() and app.still_stands(q)),
        'requests', case when f.owner_id = auth.uid() then app.who_asked(f.id) end,
        'book', jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'published_year', b.published_year,
          'cover_url', b.cover_url)
      ) order by fc.created_at desc)
      from public.shared_file_clubs fc
      join public.shared_files f on f.id = fc.file_id
      -- With the cover the rest of the club's library shows it with.
      cross join lateral public.shown_book(pg_catalog.jsonb_populate_record(null::public.club_library_books,
        pg_catalog.jsonb_build_object('club_id', p_club, 'book_id', f.book_id))) b
      where fc.club_id = p_club and app.file_offered(f.id, p_club, auth.uid())
    ), '[]')
  );
$$;

-- Takes a copy for one device, or says why not:
--   not_shared   it isn't lent to them (any more)
--   other_phone  they have it offline on another device
--   in_use       every copy is, for a clubmate
--   offline      every copy is on somebody's phone with the owner's yes, for the owner
create function app.take_copy(p_file uuid, p_reader uuid, p_phone uuid)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  f public.shared_files;
  mine public.file_readers;
  v_over int;
begin
  -- One at a time for each file, so two people can't take the last copy together.
  select * into f from public.shared_files where id = p_file for update;
  if not found or p_phone is null then return 'not_shared'; end if;
  if f.owner_id <> p_reader and not app.file_offered(p_file, p_reader) then return 'not_shared'; end if;
  -- Books that were closed without a word.
  delete from public.file_readers r where r.file_id = p_file and r.reader_id <> p_reader and not app.has_copy(r)
    and r.seen_at < now() - interval '1 day' and coalesce(r.offline_until, '-infinity') < now() - interval '1 day';
  select * into mine from public.file_readers r where r.file_id = p_file and r.reader_id = p_reader;
  if mine.offline_until > now() then
    return case when mine.phone <> p_phone then 'other_phone' when not app.may_keep(mine) then 'not_shared' end;
  end if;
  select count(*)::int + 1 - f.copies into v_over
  from public.file_readers r where r.file_id = p_file and r.reader_id <> p_reader and app.has_copy(r);
  if v_over > 0 then
    if f.owner_id <> p_reader then return 'in_use'; end if;
    if (select count(*) from public.file_readers r where r.file_id = p_file and r.reader_id <> p_reader and r.offline_until is null and app.has_copy(r)) < v_over then
      return 'offline';
    end if;
    update public.file_readers set wanted_at = now()
    where file_id = p_file and reader_id in (
      select r.reader_id from public.file_readers r
      where r.file_id = p_file and r.reader_id <> p_reader and r.offline_until is null and app.has_copy(r)
      order by r.opened_at desc limit v_over);
  end if;
  insert into public.file_readers (file_id, reader_id, phone) values (p_file, p_reader, p_phone)
  on conflict (file_id, reader_id) do update
    set phone = excluded.phone, opened_at = now(), seen_at = now(), offline_until = null, wanted_at = null;
  return null;
end;
$$;

-- Opening a book, a clubmate's or your own that you share. A clubmate is
-- told where in its owner's iCloud it is. Asked again for one they have offline, it says that and changes nothing.
create function public.open_book_file(p_file uuid, p_phone uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare v_why text := app.take_copy(p_file, auth.uid(), p_phone);
begin
  if v_why is not null then
    return jsonb_build_object('open', false, 'why', v_why, 'readers', case when v_why = 'not_shared' then '[]' else app.who_has_it(p_file) end);
  end if;
  return jsonb_build_object('open', true, 'url', (
    select f.cloud_url from public.shared_files f where f.id = p_file and f.owner_id <> auth.uid()));
end;
$$;

-- "It's still open here", every few seconds. Says when it has to close, and why:
--   owner        its owner opened it, or wants it back
--   other_phone  they opened it on another of their devices
-- and what take_copy says when the copy was let go meanwhile (a phone that slept) and is gone.
create function public.keep_book_open(p_file uuid, p_phone uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  mine public.file_readers;
  v_owns boolean := exists (select 1 from public.shared_files f where f.id = p_file and f.owner_id = auth.uid());
  v_why text;
begin
  select * into mine from public.file_readers r where r.file_id = p_file and r.reader_id = auth.uid() for update;
  if v_owns then
    -- Two of the owner's devices are one reader, and neither closes the other.
    update public.file_readers set seen_at = now() where file_id = p_file and reader_id = auth.uid() and app.has_copy(mine);
    if found then return jsonb_build_object('open', true); end if;
    v_why := app.take_copy(p_file, auth.uid(), p_phone);
  elsif mine.wanted_at is not null then
    v_why := 'owner';
  elsif app.has_copy(mine) and mine.phone <> p_phone then
    v_why := 'other_phone';
  elsif app.may_keep(mine) then
    update public.file_readers set seen_at = now() where file_id = p_file and reader_id = auth.uid();
  else
    v_why := app.take_copy(p_file, auth.uid(), p_phone);
  end if;
  if v_why = 'not_shared' then
    delete from public.file_readers where file_id = p_file and reader_id = auth.uid() and offline_until is null;
  end if;
  return jsonb_build_object('open', v_why is null, 'why', v_why, 'readers', case when v_why in ('in_use', 'offline') then app.who_has_it(p_file) else '[]' end);
end;
$$;

create function public.close_book_file(p_file uuid, p_phone uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  delete from public.file_readers where file_id = p_file and reader_id = auth.uid() and phone = p_phone and offline_until is null;
$$;

-- ---------------------------------------------------------------------------
-- Taking one offline

create function app.file_notify(p_file uuid, p_to uuid, p_kind text, p_subject uuid, p_data jsonb)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform app.notify(p_to, p_kind, auth.uid(),
    -- A club they both see it in, where the answer is given.
    (select fc.club_id from public.shared_file_clubs fc where fc.file_id = p_file and app.file_offered(p_file, fc.club_id, p_to)
      and app.file_offered(p_file, fc.club_id, auth.uid()) order by fc.created_at limit 1),
    p_subject,
    (select jsonb_build_object('book_id', b.id, 'book_title', b.title) from public.shared_files f join public.books b on b.id = f.book_id where f.id = p_file) || p_data);
exception when others then
  -- A notification that fails never undoes the answer.
  raise warning 'book file notification failed: %', sqlerrm;
end;
$$;

-- "Can I borrow this for 3 days?" Asked again, it replaces the question.
create function public.ask_for_offline(p_file uuid, p_days int)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_owner uuid := (select owner_id from public.shared_files where id = p_file);
  v_id uuid;
begin
  if v_owner is null or v_owner = auth.uid() or not app.file_offered(p_file, auth.uid()) then raise exception 'not_shared' using errcode = '42501'; end if;
  if exists (select 1 from public.file_requests q where q.file_id = p_file and q.reader_id = auth.uid() and q.status = 'declined' and app.still_stands(q)) then
    raise exception 'said_no' using errcode = 'P0001';
  end if;
  perform public.cancel_offline_request(p_file);
  delete from public.file_requests where file_id = p_file and reader_id = auth.uid();
  insert into public.file_requests (file_id, reader_id, days) values (p_file, auth.uid(), p_days) returning id into v_id;
  perform app.file_notify(p_file, v_owner, 'file_request', v_id, jsonb_build_object('days', p_days));
end;
$$;

create function public.cancel_offline_request(p_file uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  with gone as (delete from public.file_requests where file_id = p_file and reader_id = auth.uid() and status <> 'declined' returning id)
  delete from public.notifications n using gone where n.subject_id = gone.id and n.kind = 'file_request' and n.read_at is null;
$$;

-- The owner's answer. A yes to somebody who has it offline already gives them the days at once;
-- anyone else starts theirs by saving the book.
create function public.answer_offline_request(p_request uuid, p_yes boolean)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare q public.file_requests;
begin
  select r.* into q from public.file_requests r join public.shared_files f on f.id = r.file_id
  where r.id = p_request and f.owner_id = auth.uid() and r.status = 'asked' for update of r;
  -- Taken back a moment ago.
  if not found then return; end if;
  delete from public.notifications where subject_id = q.id and kind = 'file_request' and read_at is null and user_id = auth.uid();
  if not p_yes then
    update public.file_requests set status = 'declined', answered_at = now() where id = q.id;
    return;
  end if;
  update public.file_readers r set offline_until = r.offline_until + make_interval(days => q.days), wanted_at = null
  where r.file_id = q.file_id and r.reader_id = q.reader_id and r.offline_until > now();
  if found then
    delete from public.file_requests where id = q.id;
  else
    update public.file_requests set status = 'allowed', answered_at = now() where id = q.id;
  end if;
  perform app.file_notify(q.file_id, q.reader_id, 'file_lent', q.file_id, jsonb_build_object('days', q.days));
end;
$$;

-- With a yes: from here on the file may be on that phone, and its days run.
create function public.take_book_offline(p_file uuid, p_phone uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  q public.file_requests;
  v_answer jsonb;
begin
  select * into q from public.file_requests r where r.file_id = p_file and r.reader_id = auth.uid() and r.status = 'allowed' and app.still_stands(r);
  if not found then return jsonb_build_object('open', false, 'why', 'not_allowed', 'readers', '[]'::jsonb); end if;
  v_answer := public.open_book_file(p_file, p_phone);
  if (v_answer ->> 'open')::boolean then
    update public.file_readers set offline_until = now() + make_interval(days => q.days) where file_id = p_file and reader_id = auth.uid();
    delete from public.file_requests where id = q.id;
  end if;
  return v_answer;
end;
$$;

-- The file is gone from that phone.
create function public.return_book_file(p_file uuid, p_phone uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  delete from public.file_readers where file_id = p_file and reader_id = auth.uid() and phone = p_phone and offline_until is not null;
$$;

-- Its owner would like an offline copy back. The phone gives it up when it hears.
create function public.ask_for_file_back(p_file uuid, p_reader uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  update public.file_readers r set wanted_at = now()
  from public.shared_files f
  where r.file_id = p_file and r.reader_id = p_reader and f.id = r.file_id and f.owner_id = auth.uid()
    and r.offline_until > now() and r.wanted_at is null;
  if found then perform app.file_notify(p_file, p_reader, 'file_asked_back', p_file, '{}'); end if;
end;
$$;

revoke execute on function app.take_copy(uuid, uuid, uuid), app.file_notify(uuid, uuid, text, uuid, jsonb) from public, anon, authenticated;

-- What a phone keeps to: the books it has offline from others, and who has which of yours. A copy in the
-- owner's iCloud that isn't among those is no longer shared, and their app deletes it.
create function public.my_book_lending()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'can_lend', exists (select 1 from public.club_memberships m where m.user_id = auth.uid() and app.club_may_lend(m.club_id)),
    'offline', coalesce((
      select jsonb_agg(jsonb_build_object('file_id', r.file_id, 'phone', r.phone, 'until', r.offline_until, 'keep', app.may_keep(r)) order by r.opened_at)
      from public.file_readers r where r.reader_id = auth.uid() and r.offline_until > now()), '[]'),
    'lent', coalesce((
      select jsonb_agg(jsonb_build_object('file_id', f.id, 'cloud_key', f.cloud_key, 'book_id', f.book_id, 'format', f.format,
        'copies', f.copies, 'readers', app.who_has_it(f.id)) order by f.created_at)
      from public.shared_files f
      where f.owner_id = auth.uid()
        and (exists (select 1 from public.shared_file_clubs fc where fc.file_id = f.id) or app.copies_free(f.id) < f.copies)), '[]')
  );
$$;

-- ---------------------------------------------------------------------------
-- The switches, for the people who run Book Worms

create function public.operator_book_lending()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not app.is_operator() then raise exception 'operators only' using errcode = '42501'; end if;
  return (
    select jsonb_build_object(
      'is_on', s.is_on, 'every_club', s.every_club,
      'open', (select count(*) from public.file_readers r where app.has_copy(r)),
      -- Theirs to choose from, and any other that was let in.
      'clubs', coalesce((
        select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'allowed', lc.club_id is not null) order by c.name)
        from public.clubs c left join app.book_lending_clubs lc on lc.club_id = c.id
        where lc.club_id is not null or app.in_club(c.id, auth.uid())), '[]'))
    from app.book_lending s);
end;
$$;

create function public.operator_set_book_lending(p_on boolean, p_every_club boolean)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if not app.is_operator() then raise exception 'operators only' using errcode = '42501'; end if;
  update app.book_lending set is_on = p_on, every_club = p_every_club, changed_at = now() where only_row;
end;
$$;

create function public.operator_set_club_lending(p_club uuid, p_allowed boolean)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if not app.is_operator() then raise exception 'operators only' using errcode = '42501'; end if;
  if p_allowed then
    insert into app.book_lending_clubs (club_id) values (p_club) on conflict do nothing;
  else
    delete from app.book_lending_clubs where club_id = p_club;
  end if;
end;
$$;

revoke execute on function
  public.share_book_file(uuid, uuid, text, uuid, text, int), public.set_shared_copies(uuid, int), public.stop_sharing_file(uuid, uuid), public.my_shared_books(),
  public.club_book_files(uuid), public.open_book_file(uuid, uuid), public.keep_book_open(uuid, uuid), public.close_book_file(uuid, uuid),
  public.ask_for_offline(uuid, int), public.cancel_offline_request(uuid),
  public.answer_offline_request(uuid, boolean), public.take_book_offline(uuid, uuid), public.return_book_file(uuid, uuid),
  public.ask_for_file_back(uuid, uuid), public.my_book_lending(), public.operator_book_lending(),
  public.operator_set_book_lending(boolean, boolean), public.operator_set_club_lending(uuid, boolean)
  from public, anon, authenticated;
grant execute on function
  public.share_book_file(uuid, uuid, text, uuid, text, int), public.set_shared_copies(uuid, int), public.stop_sharing_file(uuid, uuid), public.my_shared_books(),
  public.club_book_files(uuid), public.open_book_file(uuid, uuid), public.keep_book_open(uuid, uuid), public.close_book_file(uuid, uuid),
  public.ask_for_offline(uuid, int), public.cancel_offline_request(uuid),
  public.answer_offline_request(uuid, boolean), public.take_book_offline(uuid, uuid), public.return_book_file(uuid, uuid),
  public.ask_for_file_back(uuid, uuid), public.my_book_lending(), public.operator_book_lending(),
  public.operator_set_book_lending(boolean, boolean), public.operator_set_club_lending(uuid, boolean)
  to authenticated;
-- ---------------------------------------------------------------------------
-- Notifications: three new kinds, in the "Friends and invites" settings group beside paper loans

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
  'file_request', 'file_lent', 'file_asked_back'
));

-- As before, plus these.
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
      or p_kind like 'duel_%' or p_kind like 'buddy_%' or p_kind like 'loan_%' or p_kind like 'file_%' then 'friends'
    when p_kind = 'cheer' then 'cheers'
    when app.is_message_kind(p_kind) then 'messages'
    else 'clubs'
  end;
$$;

-- As before: a question can be taken back and asked again, so it notifies at most 3 times a day.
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
  if p_actor is not null and p_kind in ('friend_request', 'club_invite', 'duel_challenge', 'guestbook', 'recommendation', 'buddy_invite', 'loan_request', 'file_request') then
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
