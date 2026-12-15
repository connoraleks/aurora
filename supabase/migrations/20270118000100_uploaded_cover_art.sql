-- Upload your own cover art (for an edition no catalog has, or a photo of your copy).
--
-- Photos go to the public `covers` bucket under covers/<user id>/. A reader's own copy
-- (user_books.cover_url) can point at one of THEIR uploads, as well as an Open Library
-- cover. Uploads show wherever the reader's pick shows (shelf, bookcase, book page, what
-- friends see them reading), but clubs never take them: a club keeps catalog art, so a
-- personal photo isn't shown to a whole club.

create function app.is_uploaded_cover(p_url text, p_user uuid)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_url ~ (
    '^(https://[a-z0-9-]+\.supabase\.co|http://127\.0\.0\.1:54321)/storage/v1/object/public/covers/'
    || p_user::text
    || '/[A-Za-z0-9_-]{1,80}\.(jpg|jpeg|png|webp)$'
  );
$$;

alter table public.user_books
  drop constraint user_books_cover_url,
  add constraint user_books_cover_url check (
    cover_url is null
    or app.is_open_library_cover(cover_url)
    or app.is_uploaded_cover(cover_url, user_id)
  );

create or replace function public.set_my_book_cover(p_book uuid, p_cover_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_cover_url is not null
     and not app.is_open_library_cover(p_cover_url)
     and not app.is_uploaded_cover(p_cover_url, auth.uid()) then
    raise exception 'covers must come from Open Library or your own upload' using errcode = '22023';
  end if;

  update public.user_books
  set cover_url = p_cover_url
  where user_id = auth.uid() and book_id = p_book;
  if not found then
    raise exception 'add the book to your shelf first' using errcode = '42501';
  end if;
end;
$$;

-- Clubs follow the owner's catalog art only; an upload leaves the club on the book's cover.
create or replace function app.club_owner_cover(p_club uuid, p_book uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when app.is_open_library_cover(ub.cover_url) then ub.cover_url end
  from public.club_memberships m
  join public.user_books ub on ub.user_id = m.user_id and ub.book_id = p_book
  where m.club_id = p_club and m.role = 'owner';
$$;

create or replace function app.user_books_cover_to_clubs()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.club_books cb
  set cover_url = case when app.is_open_library_cover(new.cover_url) then new.cover_url end
  where cb.book_id = new.book_id
    and not cb.cover_chosen
    and exists (
      select 1 from public.club_memberships m
      where m.club_id = cb.club_id and m.user_id = new.user_id and m.role = 'owner'
    );
  return null;
end;
$$;

-- Skipped where there's no storage schema (the plain-Postgres test shim).
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('covers', 'covers', true, 4194304, array['image/jpeg', 'image/png', 'image/webp'])
    on conflict (id) do update
      set public = excluded.public,
          file_size_limit = excluded.file_size_limit,
          allowed_mime_types = excluded.allowed_mime_types;

    execute $p$
      create policy covers_insert_own on storage.objects for insert to authenticated
        with check (bucket_id = 'covers' and (storage.foldername(name))[1] = (select auth.uid())::text)
    $p$;
    execute $p$
      create policy covers_update_own on storage.objects for update to authenticated
        using (bucket_id = 'covers' and (storage.foldername(name))[1] = (select auth.uid())::text)
        with check (bucket_id = 'covers' and (storage.foldername(name))[1] = (select auth.uid())::text)
    $p$;
    execute $p$
      create policy covers_delete_own on storage.objects for delete to authenticated
        using (bucket_id = 'covers' and (storage.foldername(name))[1] = (select auth.uid())::text)
    $p$;
    -- Listing your own folder (to clean up photos no longer used). Public URLs don't need it.
    execute $p$
      create policy covers_select_own on storage.objects for select to authenticated
        using (bucket_id = 'covers' and (storage.foldername(name))[1] = (select auth.uid())::text)
    $p$;
  end if;
end;
$$;
