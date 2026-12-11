-- Titles in the reader's language.
--
-- Open Library files translated books under their original title, so "Roadside Picnic"
-- was saved as "Пикник на обочине". The automatic check (refresh_book_cover) can now also
-- give a book the title of an edition in the reader's language, once: only while the book
-- hasn't been checked yet, so nobody can keep renaming a shared book.

drop function public.refresh_book_cover(uuid, text, text);

create function public.refresh_book_cover(
  p_book uuid,
  p_cover_url text default null,
  p_open_library_id text default null,
  p_title text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old text;
  v_checked timestamptz;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if not app.reads_book(p_book) then
    raise exception 'add the book to your shelf first' using errcode = '42501';
  end if;
  if p_cover_url is not null and not app.is_open_library_cover(p_cover_url) then
    raise exception 'covers must come from Open Library' using errcode = '22023';
  end if;
  if p_open_library_id is not null and p_open_library_id !~ '^OL[0-9]{1,12}W$' then
    raise exception 'bad Open Library id' using errcode = '22023';
  end if;
  if p_title is not null and char_length(trim(p_title)) not between 1 and 500 then
    raise exception 'bad title' using errcode = '22023';
  end if;

  select cover_url, cover_checked_at into v_old, v_checked from public.books where id = p_book for update;

  update public.books b
  set cover_url = coalesce(p_cover_url, b.cover_url),
      title = case when v_checked is null and p_title is not null then trim(p_title) else b.title end,
      cover_checked_at = now(),
      open_library_id = coalesce(
        b.open_library_id,
        case when not exists (select 1 from public.books x where x.open_library_id = p_open_library_id) then p_open_library_id end
      )
  where b.id = p_book;
  return p_cover_url is not null and p_cover_url is distinct from v_old;
end;
$$;

revoke execute on function public.refresh_book_cover(uuid, text, text, text) from public, anon;
grant execute on function public.refresh_book_cover(uuid, text, text, text) to authenticated;

-- Re-check books saved under a title with no Latin letters (Cyrillic, Japanese…), so the
-- next check can give them the reader's-language title.
update public.books set cover_checked_at = null where title !~ '[A-Za-z]';
