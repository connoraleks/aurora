-- Lending book files inside a club, from a member's own computer.
--
-- A member runs a small program at home (home-server/) that holds their books. They say which
-- book a club may borrow and how many copies they own. A clubmate borrows one, their phone gets
-- the file straight from that computer, and gives it back within three weeks.
--
-- What is here: who shares which book with which club, how many copies, who has one until when,
-- and where that member's computer answers. What is never here: a book file, a file's name, or
-- anything about a member's books they haven't shared. The address is told only to its owner and,
-- one ticket at a time, to somebody who has a book from it.
--
-- The copies:
--   * A copy is out from the moment it is borrowed until the borrower's phone says the file is
--     gone, or its last day has passed (the phone locks and deletes it by itself then, online or
--     not). Asking for it back early doesn't free it sooner than that, because the file may still
--     be on a phone with no signal.
--   * While its owner is reading a book, one copy is theirs.
--   * One count for each member's file, however many clubs it is shared with.
--
-- The switches (app.book_lending, app.book_lending_clubs): off everywhere, on for chosen clubs, or
-- on for every club, which is how it starts (Connor's choice, 2026-12-27). Turning it off ends
-- every loan: no more files are handed out, and phones delete what they have the next time they
-- are online. No app update is needed.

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
-- The computers

create table public.book_servers (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles (id) on delete cascade,
  name text not null constraint book_servers_name check (char_length(name) between 1 and 60),
  -- What the program proves itself with. Only its fingerprint is kept.
  secret_hash bytea not null,
  -- Where it answers: from anywhere, and on its own network.
  address text constraint book_servers_address check (address ~ '^https://[a-z0-9.-]{1,253}(:[0-9]{1,5})?$'),
  home_address text constraint book_servers_home_address
    check (home_address ~ '^http://(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)[0-9.]{3,11}:[0-9]{1,5}$'),
  last_seen_at timestamptz,
  created_at timestamptz not null default now()
);
create index book_servers_owner_idx on public.book_servers (owner_id);
comment on table public.book_servers is 'Computers members lend book files from. The address of each, never what is on it.';

create table app.book_server_codes (
  owner_id uuid primary key references public.profiles (id) on delete cascade,
  code_hash bytea not null unique,
  expires_at timestamptz not null
);
revoke all on app.book_server_codes from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- What is shared, and who has it

create table public.shared_files (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles (id) on delete cascade,
  -- Gone when its computer was disconnected; the row stays so copies still out are still counted.
  server_id uuid references public.book_servers (id) on delete set null,
  -- The computer's own word for the file. It says nothing about its name.
  file_key text not null constraint shared_files_key check (file_key ~ '^[a-f0-9]{32}$'),
  book_id uuid not null references public.books (id) on delete cascade,
  format text not null constraint shared_files_format check (format in ('ebook', 'comic', 'audiobook')),
  copies smallint not null default 1 constraint shared_files_copies check (copies between 1 and 10),
  created_at timestamptz not null default now(),
  -- One count for each book, so nobody lends the same copy twice under two files.
  unique (owner_id, book_id, format)
);
create index shared_files_server_idx on public.shared_files (server_id);
create index shared_files_book_idx on public.shared_files (book_id);

create table public.shared_file_clubs (
  file_id uuid not null references public.shared_files (id) on delete cascade,
  club_id uuid not null references public.clubs (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (file_id, club_id)
);
create index shared_file_clubs_club_idx on public.shared_file_clubs (club_id);

create table public.file_loans (
  id uuid primary key default gen_random_uuid(),
  file_id uuid not null references public.shared_files (id) on delete cascade,
  club_id uuid references public.clubs (id) on delete set null,
  borrower_id uuid not null references public.profiles (id) on delete cascade,
  borrowed_at timestamptz not null default now(),
  due_at timestamptz not null,
  -- The borrower's phones and iPads that were let in to get the file, so they may have it: an id
  -- the app makes up, which says nothing about the device.
  phones uuid[] not null default '{}' check (cardinality(phones) <= 5),
  -- Its owner asked for it back, or the borrower returned it on one of them.
  recalled_at timestamptz,
  -- The file is gone from all of them.
  returned_at timestamptz
);
create unique index file_loans_one_each_idx on public.file_loans (file_id, borrower_id) where returned_at is null;
create index file_loans_borrower_idx on public.file_loans (borrower_id) where returned_at is null;
create index file_loans_club_idx on public.file_loans (club_id);

-- A ticket lets one phone in to one computer for an hour.
create table app.book_tickets (
  token_hash bytea primary key,
  server_id uuid not null references public.book_servers (id) on delete cascade,
  -- Null for the owner's own.
  loan_id uuid references public.file_loans (id) on delete cascade,
  expires_at timestamptz not null
);
create index book_tickets_server_idx on app.book_tickets (server_id);
create index book_tickets_loan_idx on app.book_tickets (loan_id);
create index book_tickets_expires_idx on app.book_tickets (expires_at);
revoke all on app.book_tickets from public, anon, authenticated;

-- Everything is read and written through the functions below. The policies are for "Download my
-- data": each side sees its own.
alter table public.book_servers enable row level security;
alter table public.shared_files enable row level security;
alter table public.shared_file_clubs enable row level security;
alter table public.file_loans enable row level security;
revoke all on public.book_servers, public.shared_files, public.shared_file_clubs, public.file_loans from anon, authenticated;
grant all on public.book_servers, public.shared_files, public.shared_file_clubs, public.file_loans to service_role;
grant select (id, owner_id, name, address, home_address, last_seen_at, created_at) on public.book_servers to authenticated;
grant select (id, owner_id, server_id, book_id, format, copies, created_at) on public.shared_files to authenticated;
grant select on public.file_loans to authenticated;
create policy book_servers_select on public.book_servers for select to authenticated using (owner_id = (select auth.uid()));
create policy shared_files_select on public.shared_files for select to authenticated using (owner_id = (select auth.uid()));
create policy file_loans_select on public.file_loans for select to authenticated using (borrower_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Rules used by the rest

create function app.fingerprint(p_text text)
returns bytea
language sql
immutable
set search_path = ''
as $$ select pg_catalog.sha256(pg_catalog.convert_to(p_text, 'UTF8')); $$;

-- 244 random bits.
create function app.random_token()
returns text
language sql
volatile
set search_path = ''
as $$ select replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''); $$;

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
      and f.server_id is not null
      and app.club_may_lend(p_club)
      and app.in_club(p_club, f.owner_id)
      and app.in_club(p_club, p_viewer)
      and not app.is_blocked_pair(f.owner_id, p_viewer)
      and not app.keeps_private(f.owner_id, f.book_id)
  );
$$;

-- Copies that may be on somebody's phone.
create function app.copies_out(p_file uuid)
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::int from public.file_loans l where l.file_id = p_file and l.returned_at is null and l.due_at > now();
$$;

create function app.owner_is_reading(p_file uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.shared_files f
    join public.user_books ub on ub.user_id = f.owner_id and ub.book_id = f.book_id and ub.status = 'reading'
    where f.id = p_file
  );
$$;

create function app.copies_free(p_file uuid)
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(0, f.copies - app.copies_out(f.id) - app.owner_is_reading(f.id)::int)
  from public.shared_files f where f.id = p_file;
$$;

-- The borrower may open the book now.
create function app.loan_is_open(p_loan uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.file_loans l
    where l.id = p_loan and l.returned_at is null and l.recalled_at is null and l.due_at > now()
      and app.file_offered(l.file_id, l.club_id, l.borrower_id)
  );
$$;

-- Who has a copy, for its owner.
create function app.who_has_it(p_file uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'user_id', l.borrower_id, 'name', p.display_name, 'due_at', l.due_at,
    'recalled', not app.loan_is_open(l.id)) order by l.due_at), '[]')
  from public.file_loans l join public.profiles p on p.id = l.borrower_id
  where l.file_id = p_file and l.returned_at is null and l.due_at > now();
$$;

revoke execute on function app.fingerprint(text), app.random_token(), app.in_club(uuid, uuid), app.file_offered(uuid, uuid, uuid),
  app.copies_out(uuid), app.owner_is_reading(uuid), app.copies_free(uuid), app.loan_is_open(uuid), app.who_has_it(uuid)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Connecting a computer

-- The code a member types on their computer: 8 letters and numbers, good once, for 15 minutes.
create function public.start_book_server_code()
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  -- No 0, O, 1, I or L, which look alike.
  letters constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  bytes bytea := pg_catalog.sha256(pg_catalog.convert_to(app.random_token(), 'UTF8'));
  code text := '';
begin
  if not exists (select 1 from public.club_memberships m where m.user_id = auth.uid() and app.club_may_lend(m.club_id)) then
    raise exception 'lending_is_off' using errcode = '42501';
  end if;
  for i in 0..7 loop
    code := code || substr(letters, 1 + (get_byte(bytes, 2 * i) * 256 + get_byte(bytes, 2 * i + 1)) % char_length(letters), 1);
  end loop;
  insert into app.book_server_codes (owner_id, code_hash, expires_at)
  values (auth.uid(), app.fingerprint(code), now() + interval '15 minutes')
  on conflict (owner_id) do update set code_hash = excluded.code_hash, expires_at = excluded.expires_at;
  return code;
end;
$$;

-- Asked by the program itself, which isn't signed in: a code for a name of its own.
create function public.connect_book_server(p_code text, p_name text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_id uuid;
  v_secret text := app.random_token();
begin
  delete from app.book_server_codes c
  where c.code_hash = app.fingerprint(upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'))) and c.expires_at > now()
  returning c.owner_id into v_owner;
  if v_owner is null then return null; end if;
  if (select count(*) from public.book_servers s where s.owner_id = v_owner) >= 5 then
    raise exception 'too_many_servers' using errcode = 'P0001';
  end if;
  insert into public.book_servers (owner_id, name, secret_hash)
  values (v_owner, coalesce(nullif(left(trim(p_name), 60), ''), 'Home computer'), app.fingerprint(v_secret))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'secret', v_secret);
end;
$$;

create function app.server_is(p_server uuid, p_secret text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select exists (select 1 from public.book_servers s where s.id = p_server and s.secret_hash = app.fingerprint(coalesce(p_secret, ''))); $$;
revoke execute on function app.server_is(uuid, text) from public, anon, authenticated;

-- "I'm on, and this is where I answer." False once its owner disconnected it.
create function public.book_server_is_on(p_server uuid, p_secret text, p_address text, p_home_address text)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if not app.server_is(p_server, p_secret) then return false; end if;
  update public.book_servers set address = p_address, home_address = p_home_address, last_seen_at = now() where id = p_server;
  return true;
end;
$$;

-- "Somebody showed me this ticket." What it is good for, or null.
create function public.check_book_ticket(p_server uuid, p_secret text, p_ticket text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case
      when t.loan_id is null then jsonb_build_object('for', 'owner')
      else jsonb_build_object('for', 'loan', 'file', f.file_key)
    end
  from app.book_tickets t
  left join public.file_loans l on l.id = t.loan_id
  left join public.shared_files f on f.id = l.file_id
  where app.server_is(p_server, p_secret)
    and t.server_id = p_server
    and t.token_hash = app.fingerprint(coalesce(p_ticket, ''))
    and t.expires_at > now()
    and (t.loan_id is null or (f.server_id = p_server and app.loan_is_open(t.loan_id)));
$$;

create function public.forget_book_server(p_server uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  delete from public.book_servers where id = p_server and owner_id = auth.uid();
$$;

create function app.new_ticket(p_server uuid, p_loan uuid)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare v_token text := app.random_token();
begin
  delete from app.book_tickets where expires_at < now();
  insert into app.book_tickets (token_hash, server_id, loan_id, expires_at)
  values (app.fingerprint(v_token), p_server, p_loan, now() + interval '1 hour');
  return v_token;
end;
$$;
revoke execute on function app.new_ticket(uuid, uuid) from public, anon, authenticated;

-- A way in to your own computer. Its address at home is only given out when it has no other: a
-- ticket sent to 192.168.1.20 on somebody else's Wi-Fi could reach another machine.
create function public.my_book_server_ticket(p_server uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare s public.book_servers;
begin
  select * into s from public.book_servers where id = p_server and owner_id = auth.uid();
  if not found then return null; end if;
  return jsonb_build_object('ticket', app.new_ticket(s.id, null), 'address', coalesce(s.address, s.home_address));
end;
$$;

-- ---------------------------------------------------------------------------
-- Sharing

create function public.share_book_file(p_club uuid, p_server uuid, p_file text, p_book uuid, p_format text, p_copies int)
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
  if not exists (select 1 from public.book_servers s where s.id = p_server and s.owner_id = auth.uid()) then
    raise exception 'not_your_server' using errcode = '42501';
  end if;
  if not exists (select 1 from public.user_books ub where ub.user_id = auth.uid() and ub.book_id = v_book) then
    raise exception 'not_in_library' using errcode = 'P0001';
  end if;
  if app.keeps_private(auth.uid(), v_book) then
    raise exception 'book_is_private' using errcode = 'P0001';
  end if;
  insert into public.shared_files (owner_id, server_id, file_key, book_id, format, copies)
  values (auth.uid(), p_server, p_file, v_book, p_format, p_copies)
  on conflict (owner_id, book_id, format) do update
    set server_id = excluded.server_id, file_key = excluded.file_key, copies = excluded.copies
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

-- Loans in that club end with it. Whoever shares a book takes it back, and so may a club's admins.
create function public.stop_sharing_file(p_file uuid, p_club uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  delete from public.shared_file_clubs fc
  using public.shared_files f
  where fc.file_id = p_file and fc.club_id = p_club and f.id = fc.file_id
    and (f.owner_id = auth.uid() or app.is_club_admin(p_club));
$$;

-- ---------------------------------------------------------------------------
-- Borrowing

-- What a club's library shows: whether it lends at all, and each book with its copies. Only its
-- owner is told who has one.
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
        'back_by', (select min(l.due_at) from public.file_loans l where l.file_id = f.id and l.returned_at is null and l.due_at > now()),
        'my_loan', (select jsonb_build_object('id', l.id, 'due_at', l.due_at, 'open', app.loan_is_open(l.id))
                    from public.file_loans l
                    where l.file_id = f.id and l.borrower_id = auth.uid() and l.returned_at is null and l.due_at > now()),
        'loans', case when f.owner_id = auth.uid() then app.who_has_it(f.id) end,
        'book', jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'published_year', b.published_year,
          'cover_url', coalesce(cb.cover_url, case when cb.id is null then ub.cover_url end, b.cover_url))
      ) order by fc.created_at desc)
      from public.shared_file_clubs fc
      join public.shared_files f on f.id = fc.file_id
      join public.books b on b.id = f.book_id
      left join public.club_books cb on cb.club_id = p_club and cb.book_id = b.id
      left join public.user_books ub on ub.user_id = auth.uid() and ub.book_id = b.id
      where fc.club_id = p_club and app.file_offered(f.id, p_club, auth.uid())
    ), '[]')
  );
$$;

create function public.borrow_book_file(p_file uuid, p_club uuid)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare v_loan uuid;
begin
  -- One at a time for each file, so two people can't take the last copy together.
  perform 1 from public.shared_files f where f.id = p_file for update;
  if not app.file_offered(p_file, p_club, auth.uid()) then
    raise exception 'not_shared' using errcode = '42501';
  end if;
  if exists (select 1 from public.shared_files f where f.id = p_file and f.owner_id = auth.uid()) then
    raise exception 'your_own' using errcode = 'P0001';
  end if;
  update public.file_loans set returned_at = due_at
  where file_id = p_file and borrower_id = auth.uid() and returned_at is null and due_at <= now();
  select id into v_loan from public.file_loans where file_id = p_file and borrower_id = auth.uid() and returned_at is null;
  if found then
    if app.loan_is_open(v_loan) then return v_loan; end if;
    raise exception 'going_back' using errcode = 'P0001';
  end if;
  if (select count(*) from public.file_loans l where l.borrower_id = auth.uid() and l.returned_at is null and l.due_at > now()) >= 5 then
    raise exception 'too_many_loans' using errcode = 'P0001';
  end if;
  if app.copies_free(p_file) < 1 then
    raise exception 'all_out' using errcode = 'P0001';
  end if;
  insert into public.file_loans (file_id, club_id, borrower_id, due_at)
  values (p_file, p_club, auth.uid(), now() + interval '21 days')
  returning id into v_loan;
  return v_loan;
end;
$$;

-- A way in to the computer that has a book you borrowed. From here on the file may be on a phone.
create function public.loan_ticket(p_loan uuid, p_phone uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare s public.book_servers;
begin
  select s2.* into s
  from public.file_loans l
  join public.shared_files f on f.id = l.file_id
  join public.book_servers s2 on s2.id = f.server_id
  where p_phone is not null and l.id = p_loan and l.borrower_id = auth.uid() and app.loan_is_open(l.id)
    and (p_phone = any (l.phones) or cardinality(l.phones) < 5)
  for update of l;
  if not found then return null; end if;
  update public.file_loans set phones = phones || p_phone where id = p_loan and not p_phone = any (phones);
  return jsonb_build_object('ticket', app.new_ticket(s.id, p_loan), 'address', coalesce(s.address, s.home_address));
end;
$$;

-- Giving a book back. A phone or iPad says so once the file is gone from it (`p_phone`); the copy is
-- free when it is gone from all of them. From the website, or while another still has it, the book
-- is asked back from the rest.
create function public.return_book_file(p_loan uuid, p_phone uuid default null)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.file_loans
  set phones = array_remove(phones, p_phone),
      returned_at = case when cardinality(array_remove(phones, p_phone)) = 0 then now() end,
      recalled_at = coalesce(recalled_at, now())
  where id = p_loan and borrower_id = auth.uid() and returned_at is null;
$$;

-- Its owner wants it back.
create function public.recall_book_file(p_loan uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.file_loans l
  set returned_at = case when cardinality(l.phones) = 0 then now() end,
      recalled_at = coalesce(l.recalled_at, now())
  from public.shared_files f
  where l.id = p_loan and f.id = l.file_id and f.owner_id = auth.uid() and l.returned_at is null;
$$;

-- What a phone keeps to: the books you have from others, and how many copies of yours are out
-- (when all are, your own file waits too).
create function public.my_book_lending()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'can_lend', exists (select 1 from public.club_memberships m where m.user_id = auth.uid() and app.club_may_lend(m.club_id)),
    'servers', coalesce((
      select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'last_seen_at', s.last_seen_at, 'reaches_out', s.address is not null) order by s.created_at)
      from public.book_servers s where s.owner_id = auth.uid()), '[]'),
    'loans', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', l.id, 'book_id', f.book_id, 'format', f.format, 'title', b.title, 'authors', b.authors,
        'owner_name', p.display_name, 'due_at', l.due_at, 'open', app.loan_is_open(l.id)) order by l.borrowed_at)
      from public.file_loans l
      join public.shared_files f on f.id = l.file_id
      join public.books b on b.id = f.book_id
      join public.profiles p on p.id = f.owner_id
      where l.borrower_id = auth.uid() and l.returned_at is null and l.due_at > now()), '[]'),
    'lent', coalesce((
      select jsonb_agg(jsonb_build_object('file_id', f.id, 'server_id', f.server_id, 'file_key', f.file_key, 'book_id', f.book_id, 'format', f.format,
        'copies', f.copies, 'out', app.copies_out(f.id),
        'back_by', (select min(l.due_at) from public.file_loans l where l.file_id = f.id and l.returned_at is null and l.due_at > now()),
        'loans', app.who_has_it(f.id)))
      from public.shared_files f
      where f.owner_id = auth.uid()
        and (exists (select 1 from public.shared_file_clubs fc where fc.file_id = f.id) or app.copies_out(f.id) > 0)), '[]')
  );
$$;

-- Two catalog entries for one book become one: what is shared follows the entry that was kept.
-- Somebody who shared both keeps the one with copies out, or the first.
create function app.shared_files_follow_join()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.shared_files f set book_id = new.merged_into
  where f.book_id = new.id
    and not exists (select 1 from public.shared_files k where k.owner_id = f.owner_id and k.format = f.format and k.book_id = new.merged_into);
  return null;
end;
$$;
create trigger books_shared_files_follow_join after update of merged_into on public.books
  for each row when (new.merged_into is not null and new.merged_into is distinct from old.merged_into)
  execute function app.shared_files_follow_join();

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
      'loans', (select count(*) from public.file_loans l where l.returned_at is null and l.due_at > now()),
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
  public.start_book_server_code(), public.connect_book_server(text, text), public.book_server_is_on(uuid, text, text, text),
  public.check_book_ticket(uuid, text, text), public.forget_book_server(uuid), public.my_book_server_ticket(uuid),
  public.share_book_file(uuid, uuid, text, uuid, text, int), public.set_shared_copies(uuid, int), public.stop_sharing_file(uuid, uuid),
  public.club_book_files(uuid), public.borrow_book_file(uuid, uuid), public.loan_ticket(uuid, uuid), public.return_book_file(uuid, uuid),
  public.recall_book_file(uuid), public.my_book_lending(), public.operator_book_lending(),
  public.operator_set_book_lending(boolean, boolean), public.operator_set_club_lending(uuid, boolean)
  from public, anon, authenticated;
grant execute on function
  public.start_book_server_code(), public.forget_book_server(uuid), public.my_book_server_ticket(uuid),
  public.share_book_file(uuid, uuid, text, uuid, text, int), public.set_shared_copies(uuid, int), public.stop_sharing_file(uuid, uuid),
  public.club_book_files(uuid), public.borrow_book_file(uuid, uuid), public.loan_ticket(uuid, uuid), public.return_book_file(uuid, uuid),
  public.recall_book_file(uuid), public.my_book_lending(), public.operator_book_lending(),
  public.operator_set_book_lending(boolean, boolean), public.operator_set_club_lending(uuid, boolean)
  to authenticated;
-- The program at home has no account: these three check its secret (or a code) themselves, and are
-- asked for it by the website (src/app/api/v1/home-server).
grant execute on function
  public.connect_book_server(text, text), public.book_server_is_on(uuid, text, text, text), public.check_book_ticket(uuid, text, text)
  to service_role;
