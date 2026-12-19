-- Our own copies of Open Library cover pictures (Connor, 2026-12-19).
--
-- Until now every reader's browser or phone downloaded each cover straight from
-- covers.openlibrary.org. The website now serves covers from /covers/ol/<id>-<size>.jpg:
-- the first request copies the picture into the public `catalog-covers` bucket, and every
-- later one (and the CDN in front of it) is served from our copy. See src/lib/stored-covers.ts.
--
-- Only the server (service role) writes to the bucket: there are no policies for readers.
-- Only covers some book, shelf copy or club already uses are copied, so nobody can fill the
-- bucket by asking for random cover ids.

create function public.is_catalog_cover(p_cover_id bigint)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with urls as (
    select array[
      'https://covers.openlibrary.org/b/id/' || p_cover_id || '-L.jpg',
      'https://covers.openlibrary.org/b/id/' || p_cover_id || '-M.jpg',
      'https://covers.openlibrary.org/b/id/' || p_cover_id || '-S.jpg'
    ] as u
  )
  select exists (select 1 from public.books b, urls where b.cover_url = any (urls.u))
      or exists (select 1 from public.user_books ub, urls where ub.cover_url = any (urls.u))
      or exists (select 1 from public.club_books cb, urls where cb.cover_url = any (urls.u));
$$;

revoke all on function public.is_catalog_cover(bigint) from public, anon, authenticated;
grant execute on function public.is_catalog_cover(bigint) to service_role;

create index if not exists books_cover_url_idx on public.books (cover_url) where cover_url is not null;
create index if not exists user_books_cover_url_idx on public.user_books (cover_url) where cover_url is not null;

-- Skipped where there's no storage schema (the plain-Postgres test shim).
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('catalog-covers', 'catalog-covers', true, 5242880, array['image/jpeg'])
    on conflict (id) do update
      set public = excluded.public,
          file_size_limit = excluded.file_size_limit,
          allowed_mime_types = excluded.allowed_mime_types;
  end if;
end;
$$;
