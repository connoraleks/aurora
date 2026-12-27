-- The club library: free books a club keeps together, for everyone in it to read or listen to.
--
-- A row says "this club has this book in its library, and this member put it there". It is a
-- pointer to a book in the catalog, whose free editions (books.standard_ebooks_id,
-- books.librivox_id) live at the free libraries themselves. Nothing here is a file, a file's
-- name, an address of anyone's storage or a word about which books a member owns: the club's
-- own book opens from each member's own copy, and their phone works that out by itself.
--
-- Who may do what:
--   * Members see their club's library.
--   * Any member adds a book, as themselves, and only one with a free edition.
--   * The member who added a book takes it off again, and so do the club's admins.
--
-- `reason` is why everyone in the club may open the book. There is one today. A book its
-- author lets the club share would be another, with its own rules; a bought book never is.

-- Free for everyone in the US: the libraries this counts only take books that are out of
-- copyright there. A Project Gutenberg number alone doesn't say so (it also holds books its
-- authors let it give away), so it doesn't count. Not a comic, and not an entry that was
-- joined into another one.
create function app.has_free_edition(p_book uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.books b
    where b.id = p_book
      and b.comic_kind is null
      and b.merged_into is null
      and (b.standard_ebooks_id is not null or b.librivox_id is not null)
  );
$$;
revoke execute on function app.has_free_edition(uuid) from public, anon;
grant execute on function app.has_free_edition(uuid) to authenticated, service_role;

-- The free books in the catalog, for "Try one of these".
create index books_free_edition_idx on public.books (id)
  where (standard_ebooks_id is not null or librivox_id is not null) and comic_kind is null and merged_into is null;

create table public.club_library_books (
  club_id uuid not null references public.clubs (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  added_by uuid default auth.uid() references public.profiles (id) on delete set null,
  reason text not null default 'free_edition' constraint club_library_books_reason check (reason in ('free_edition')),
  created_at timestamptz not null default now(),
  primary key (club_id, book_id)
);
create index club_library_books_recent_idx on public.club_library_books (club_id, created_at desc);
create index club_library_books_book_idx on public.club_library_books (book_id);
create index club_library_books_added_by_idx on public.club_library_books (added_by);
comment on table public.club_library_books is 'Free books a club keeps in its library. Pointers to the catalog only: never a file, or where a member keeps theirs.';

alter table public.club_library_books enable row level security;

create policy club_library_books_select on public.club_library_books for select to authenticated
  using (app.is_club_member(club_id));
create policy club_library_books_insert on public.club_library_books for insert to authenticated
  with check (added_by = (select auth.uid()) and app.is_club_member(club_id) and app.has_free_edition(book_id));
create policy club_library_books_delete on public.club_library_books for delete to authenticated
  using (app.is_club_admin(club_id) or (added_by = (select auth.uid()) and app.is_club_member(club_id)));

revoke all on public.club_library_books from anon, authenticated;
grant select, delete on public.club_library_books to authenticated;
grant insert (club_id, book_id) on public.club_library_books to authenticated;
grant all on public.club_library_books to service_role;

-- An app still showing an entry that was joined into another adds the one that was kept, and
-- a library stops at 200 books, so nobody can fill it without end.
create function app.club_library_books_before_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.book_id := app.current_book(new.book_id);
  if (select count(*) from public.club_library_books s where s.club_id = new.club_id) >= 200
     and not exists (select 1 from public.club_library_books s where s.club_id = new.club_id and s.book_id = new.book_id) then
    raise exception 'club_library_full' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger club_library_books_before_insert before insert on public.club_library_books
  for each row execute function app.club_library_books_before_insert();

-- Two catalog entries for one book become one (app.join_books): the library follows the entry
-- that was kept, and a club that had both keeps the first it added. A trigger rather than one
-- more table in that function's list, because a club may well have both, which would stop the
-- join. If a join is undone the library stays with the entry it moved to.
create function app.club_library_follows_join()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.club_library_books kept
  set created_at = joined.created_at, added_by = joined.added_by
  from public.club_library_books joined
  where kept.book_id = new.merged_into and joined.book_id = new.id
    and joined.club_id = kept.club_id and joined.created_at < kept.created_at;
  delete from public.club_library_books joined
  where joined.book_id = new.id
    and exists (select 1 from public.club_library_books kept where kept.club_id = joined.club_id and kept.book_id = new.merged_into);
  update public.club_library_books set book_id = new.merged_into where book_id = new.id;
  return null;
end;
$$;
create trigger books_club_library_follows_join after update of merged_into on public.books
  for each row when (new.merged_into is not null and new.merged_into is distinct from old.merged_into)
  execute function app.club_library_follows_join();

-- Which cover a book in the club's library wears (20270315000100): the club's own when the club
-- reads it too, else your copy's, else the catalog's. With the caller's rights, as the others.
create function public.shown_book(public.club_library_books)
returns setof public.books
rows 1
language sql
stable
as $$
  select shown.*
  from public.books b
  left join public.club_books cb on cb.club_id = $1.club_id and cb.book_id = b.id
  left join public.user_books ub on ub.user_id = auth.uid() and ub.book_id = b.id
  cross join lateral pg_catalog.jsonb_populate_record(
    b, pg_catalog.jsonb_build_object('cover_url', coalesce(cb.cover_url, case when cb.id is null then ub.cover_url end, b.cover_url))
  ) shown
  where b.id = $1.book_id;
$$;
revoke all on function public.shown_book(public.club_library_books) from public, anon;
grant execute on function public.shown_book(public.club_library_books) to authenticated, service_role;

-- A book is asked about once (set_book_sources), and the free libraries keep adding more. When
-- somebody adds a book to a club's library that had no free edition the first time, the server
-- asks again and fills in what was missing. It never changes an answer that is there.
create function public.add_free_editions(p_book uuid, p_standard_ebooks text, p_librivox text)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.books
  set standard_ebooks_id = coalesce(standard_ebooks_id, case
        when char_length(p_standard_ebooks) <= 200 and p_standard_ebooks ~ '^[a-z0-9_-]+(/[a-z0-9_-]+){1,3}$' then p_standard_ebooks
      end),
      librivox_id = coalesce(librivox_id, case when p_librivox ~ '^[1-9][0-9]{0,8}$' then p_librivox end)
  where id = p_book;
$$;
revoke execute on function public.add_free_editions(uuid, text, text) from public, anon, authenticated;
grant execute on function public.add_free_editions(uuid, text, text) to service_role;
