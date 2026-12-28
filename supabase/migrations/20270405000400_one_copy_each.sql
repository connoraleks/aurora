-- One copy for each member who shares a book (Connor, 2026-12-28).
--
-- Sharing a book asked how many copies its owner has, and any number would do. Now nobody says a
-- number: a file is one copy, and a club has as many copies of a book as it has members sharing it.
-- One more shares it, and one more clubmate can read at the same time; one stops, and it is one
-- fewer. Whichever of them is free opens, so nobody has to know whose to ask for. The rest of the
-- rules in 20270405000200_book_file_lending.sql stay as they are.

create function app.is_free(p_file uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select not exists (select 1 from public.file_readers r where r.file_id = p_file and app.has_copy(r)); $$;
revoke execute on function app.is_free(uuid) from public, anon, authenticated;

-- As before, without a number of copies.
drop function public.share_book_file(uuid, uuid, text, uuid, text, int);
create function public.share_book_file(p_club uuid, p_key uuid, p_url text, p_book uuid, p_format text)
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
  insert into public.shared_files (owner_id, cloud_key, cloud_url, book_id, format)
  values (auth.uid(), p_key, p_url, v_book, p_format)
  on conflict (owner_id, book_id, format) do update
    set cloud_key = excluded.cloud_key, cloud_url = excluded.cloud_url
  returning id into v_id;
  insert into public.shared_file_clubs (file_id, club_id) values (v_id, p_club) on conflict do nothing;
  return v_id;
end;
$$;
revoke execute on function public.share_book_file(uuid, uuid, text, uuid, text) from public, anon;
grant execute on function public.share_book_file(uuid, uuid, text, uuid, text) to authenticated;

drop function public.set_shared_copies(uuid, int);

-- As before, without the number.
create or replace function public.my_shared_books()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', f.id, 'title', b.title, 'format', f.format, 'clubs', c.clubs,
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

-- As before. Each member's copy is a row of its own, free or not; the apps show those of one book
-- and format together.
create or replace function public.club_book_files(p_club uuid)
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
        'free', app.is_free(f.id),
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

-- Takes the copy for one device, or says why not:
--   not_shared   it isn't lent to them (any more)
--   other_phone  they have it offline on another device
--   in_use       somebody has it, for a clubmate
--   offline      it is on somebody's phone with the owner's yes, for the owner
create or replace function app.take_copy(p_file uuid, p_reader uuid, p_phone uuid)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  f public.shared_files;
  mine public.file_readers;
begin
  -- One at a time for each file, so two people can't take the same copy.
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
  if exists (select 1 from public.file_readers r where r.file_id = p_file and r.reader_id <> p_reader and app.has_copy(r)) then
    if f.owner_id <> p_reader then return 'in_use'; end if;
    if exists (select 1 from public.file_readers r where r.file_id = p_file and r.reader_id <> p_reader and r.offline_until > now()) then return 'offline'; end if;
    update public.file_readers r set wanted_at = now() where r.file_id = p_file and r.reader_id <> p_reader and app.has_copy(r);
  end if;
  insert into public.file_readers (file_id, reader_id, phone) values (p_file, p_reader, p_phone)
  on conflict (file_id, reader_id) do update
    set phone = excluded.phone, opened_at = now(), seen_at = now(), offline_until = null, wanted_at = null;
  return null;
end;
$$;

-- The copies of a book somebody can borrow, through any of their clubs: this file, and every other
-- member's of the same book and format. First the one they have already, so nobody takes two, then
-- the one asked for, then those that are free.
create function app.copies_for(p_file uuid, p_reader uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select k.id
  from public.shared_files f
  join public.shared_files k on k.book_id = f.book_id and k.format = f.format
  where f.id = p_file and k.owner_id <> p_reader and app.file_offered(k.id, p_reader)
  order by exists (select 1 from public.file_readers r where r.file_id = k.id and r.reader_id = p_reader and app.has_copy(r)) desc,
    k.id = p_file desc, app.is_free(k.id) desc, k.created_at;
$$;
revoke execute on function app.copies_for(uuid, uuid) from public, anon, authenticated;

-- As before, but any free copy of the book will do. The answer says which one it is and whose: the
-- phone reads that one, and says so while it is open. Your own is always yours to open, and while it
-- is on somebody's phone with your yes, you may have a clubmate's free copy like anybody else.
create or replace function public.open_book_file(p_file uuid, p_phone uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_owns boolean := exists (select 1 from public.shared_files f where f.id = p_file and f.owner_id = auth.uid());
  v_file uuid := p_file;
  v_why text := 'not_shared';
begin
  -- All of its copies at once and in one order, so two people can't wait for each other.
  perform 1 from public.shared_files k
  where (k.book_id, k.format) = (select f.book_id, f.format from public.shared_files f where f.id = p_file)
  order by k.id for update;
  if v_owns then v_why := app.take_copy(p_file, auth.uid(), p_phone); end if;
  if v_why is not null then
    for v_file in select app.copies_for(p_file, auth.uid()) loop
      declare v_no text := app.take_copy(v_file, auth.uid(), p_phone);
      begin
        if v_no is null or v_no = 'other_phone' then v_why := v_no; exit; end if;
        if not v_owns and v_no = 'in_use' then v_why := v_no; end if;
      end;
    end loop;
  end if;
  if v_why is not null then
    return jsonb_build_object('open', false, 'why', v_why, 'readers', case
      when v_why = 'not_shared' then '[]'
      when v_owns then app.who_has_it(p_file)
      else (select coalesce(jsonb_agg(r), '[]') from app.copies_for(p_file, auth.uid()) c, jsonb_array_elements(app.who_has_it(c)) r) end);
  end if;
  return (select jsonb_build_object('open', true, 'file_id', f.id, 'owner', case when f.owner_id <> auth.uid() then app.display_name_of(f.owner_id) end,
      -- Your own book is on your phone.
      'url', case when not v_owns then f.cloud_url end)
    from public.shared_files f where f.id = v_file);
end;
$$;

-- As before: the copy whose owner said yes, and no other.
create or replace function public.take_book_offline(p_file uuid, p_phone uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  q public.file_requests;
  v_why text;
begin
  select * into q from public.file_requests r where r.file_id = p_file and r.reader_id = auth.uid() and r.status = 'allowed' and app.still_stands(r);
  if not found then return jsonb_build_object('open', false, 'why', 'not_allowed', 'readers', '[]'::jsonb); end if;
  v_why := app.take_copy(p_file, auth.uid(), p_phone);
  if v_why is not null then
    return jsonb_build_object('open', false, 'why', v_why, 'readers', case when v_why = 'not_shared' then '[]' else app.who_has_it(p_file) end);
  end if;
  update public.file_readers set offline_until = now() + make_interval(days => q.days) where file_id = p_file and reader_id = auth.uid();
  delete from public.file_requests where id = q.id;
  return (select jsonb_build_object('open', true, 'file_id', f.id, 'url', f.cloud_url) from public.shared_files f where f.id = p_file);
end;
$$;

-- As before, without the number.
create or replace function public.my_book_lending()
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
        'readers', app.who_has_it(f.id)) order by f.created_at)
      from public.shared_files f
      where f.owner_id = auth.uid()
        and (exists (select 1 from public.shared_file_clubs fc where fc.file_id = f.id) or not app.is_free(f.id))), '[]')
  );
$$;

drop function app.copies_free(uuid);
alter table public.shared_files drop column copies;
