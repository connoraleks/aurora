-- Club cover art: what a club shows for its book.
--
-- By default a club shows its owner's cover art for that book (their own pick, from
-- user_books.cover_url), kept in step by triggers. The owner and admins can pick another
-- edition for the club with set_club_book_cover; that sticks until they reset it.
-- Clients show coalesce(club_books.cover_url, books.cover_url).

alter table public.club_books
  add column cover_url text,
  -- True once an admin picked the club's cover; the owner's art no longer follows.
  add column cover_chosen boolean not null default false,
  add constraint club_books_cover_url check (
    cover_url is null or cover_url ~ '^https://covers\.openlibrary\.org/b/id/[0-9]{1,12}-[SML]\.jpg$'
  );

create function app.club_owner_cover(p_club uuid, p_book uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select ub.cover_url
  from public.club_memberships m
  join public.user_books ub on ub.user_id = m.user_id and ub.book_id = p_book
  where m.club_id = p_club and m.role = 'owner';
$$;

-- New club book: start from the owner's art.
create function app.club_books_default_cover()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not new.cover_chosen then
    new.cover_url := app.club_owner_cover(new.club_id, new.book_id);
  end if;
  return new;
end;
$$;

create trigger club_books_default_cover before insert on public.club_books
  for each row execute function app.club_books_default_cover();

-- The owner changes their art: clubs they own follow, unless an admin picked one.
create function app.user_books_cover_to_clubs()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.club_books cb
  set cover_url = new.cover_url
  where cb.book_id = new.book_id
    and not cb.cover_chosen
    and exists (
      select 1 from public.club_memberships m
      where m.club_id = cb.club_id and m.user_id = new.user_id and m.role = 'owner'
    );
  return null;
end;
$$;

create trigger user_books_cover_to_clubs after insert or update of cover_url on public.user_books
  for each row execute function app.user_books_cover_to_clubs();

-- Ownership moves: follow the new owner's art.
create function app.club_owner_cover_follow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.role = 'owner' and (tg_op = 'INSERT' or old.role is distinct from 'owner') then
    update public.club_books cb
    set cover_url = app.club_owner_cover(cb.club_id, cb.book_id)
    where cb.club_id = new.club_id and not cb.cover_chosen;
  end if;
  return null;
end;
$$;

create trigger club_memberships_owner_cover after insert or update of role on public.club_memberships
  for each row execute function app.club_owner_cover_follow();

-- Admins pick the club's cover art (null goes back to following the owner's).
create function public.set_club_book_cover(p_club_book uuid, p_cover_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_club uuid;
  v_book uuid;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select club_id, book_id into v_club, v_book from public.club_books where id = p_club_book;
  if v_club is null or not app.is_club_admin(v_club) then
    raise exception 'only club admins can choose the club''s cover' using errcode = '42501';
  end if;
  if p_cover_url is not null and not app.is_open_library_cover(p_cover_url) then
    raise exception 'covers must come from Open Library' using errcode = '22023';
  end if;

  update public.club_books
  set cover_url = coalesce(p_cover_url, app.club_owner_cover(v_club, v_book)),
      cover_chosen = p_cover_url is not null
  where id = p_club_book;
end;
$$;

revoke execute on function public.set_club_book_cover(uuid, text) from public, anon;
grant execute on function public.set_club_book_cover(uuid, text) to authenticated;
