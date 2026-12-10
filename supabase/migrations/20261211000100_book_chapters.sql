-- Chapters: the common language between formats.
--
-- Each book can carry two chapter lists, both metadata only:
--   * text:  where each chapter starts, as a percent of the ebook/print text
--            (the iPhone reader measures it from the EPUB; members can also type it in)
--   * audio: where each chapter starts in the audiobook, in seconds, plus the runtime
--            (from Audnexus by Audible ASIN, or typed in)
-- Clients match the two lists by chapter title, so "Chapter 12, 14:03 in" from a
-- listener becomes the same percent as page 210 for a reader, and back again.
--
-- No book files: titles and positions only.

alter table public.books
  add column audible_asin text,
  add column audio_seconds int,
  add column text_chapters_source text,
  add column audio_chapters_source text,
  add column chapters_updated_at timestamptz,
  add constraint books_asin_format check (audible_asin is null or audible_asin ~ '^[0-9A-Z]{10}$'),
  add constraint books_audio_seconds check (audio_seconds is null or audio_seconds > 0),
  add constraint books_text_chapters_source check (text_chapters_source is null or text_chapters_source in ('epub', 'manual')),
  add constraint books_audio_chapters_source check (audio_chapters_source is null or audio_chapters_source in ('audnexus', 'manual'));

create table public.book_chapters (
  book_id uuid not null references public.books (id) on delete cascade,
  kind text not null,
  idx smallint not null,
  title text not null,
  start_percent numeric(6, 3),
  start_seconds int,
  primary key (book_id, kind, idx),
  constraint book_chapters_kind check (kind in ('text', 'audio')),
  constraint book_chapters_idx check (idx between 0 and 999),
  constraint book_chapters_title check (char_length(title) between 1 and 200),
  constraint book_chapters_start check (
    (kind = 'text' and start_percent between 0 and 100 and start_seconds is null)
    or (kind = 'audio' and start_seconds >= 0 and start_percent is null)
  )
);

alter table public.book_chapters enable row level security;

-- Shared catalog metadata, like books: anyone signed in can read it.
create policy book_chapters_select on public.book_chapters for select to authenticated using (true);
-- Supabase no longer grants table access to the API roles automatically.
grant select on public.book_chapters to authenticated;
grant all on public.book_chapters to service_role;

-- Writes go through set_book_chapters(), which checks the caller reads the book.
create function app.reads_book(p_book uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.user_books where user_id = auth.uid() and book_id = p_book)
    or exists (select 1 from public.club_books cb where cb.book_id = p_book and app.is_club_member(cb.club_id));
$$;

-- Replace one of a book's chapter lists.
--   p_chapters: [{ "title": "Chapter 1", "start": 0 }, ...] in reading order; start is a
--               percent for 'text' and seconds for 'audio'. An empty array clears the list.
--   p_audio_seconds / p_audible_asin: the audiobook's runtime and ASIN (audio lists only).
-- Starts must not go backwards. Callers must have the book on their shelf or in a club.
create function public.set_book_chapters(
  p_book uuid,
  p_kind text,
  p_chapters jsonb,
  p_source text default 'manual',
  p_audio_seconds int default null,
  p_audible_asin text default null
)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int;
  v_prev numeric := -1;
  v_item jsonb;
  v_start numeric;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if not app.reads_book(p_book) then
    raise exception 'add the book to your shelf first' using errcode = '42501';
  end if;
  if p_kind not in ('text', 'audio') then
    raise exception 'kind must be text or audio' using errcode = '22023';
  end if;
  if (p_kind = 'text' and p_source not in ('epub', 'manual'))
     or (p_kind = 'audio' and p_source not in ('audnexus', 'manual')) then
    raise exception 'unknown chapter source' using errcode = '22023';
  end if;
  if jsonb_typeof(p_chapters) <> 'array' or jsonb_array_length(p_chapters) > 1000 then
    raise exception 'chapters must be a list of at most 1000' using errcode = '22023';
  end if;
  if p_kind = 'audio' and jsonb_array_length(p_chapters) > 0 and coalesce(p_audio_seconds, 0) <= 0 then
    raise exception 'audio chapters need the audiobook length' using errcode = '22023';
  end if;

  for v_item in select value from jsonb_array_elements(p_chapters) loop
    v_start := (v_item ->> 'start')::numeric;
    if v_start is null or v_start < v_prev then
      raise exception 'chapter starts must be in order' using errcode = '22023';
    end if;
    if p_kind = 'audio' and v_start > p_audio_seconds then
      raise exception 'a chapter starts after the end of the audiobook' using errcode = '22023';
    end if;
    v_prev := v_start;
  end loop;

  delete from public.book_chapters where book_id = p_book and kind = p_kind;

  insert into public.book_chapters (book_id, kind, idx, title, start_percent, start_seconds)
  select
    p_book,
    p_kind,
    (e.ord - 1)::smallint,
    left(coalesce(nullif(trim(e.value ->> 'title'), ''), 'Chapter ' || e.ord), 200),
    case when p_kind = 'text' then round((e.value ->> 'start')::numeric, 3) end,
    case when p_kind = 'audio' then round((e.value ->> 'start')::numeric)::int end
  from jsonb_array_elements(p_chapters) with ordinality as e(value, ord);
  get diagnostics v_count = row_count;

  update public.books
  set text_chapters_source = case when p_kind = 'text' then case when v_count > 0 then p_source end else text_chapters_source end,
      audio_chapters_source = case when p_kind = 'audio' then case when v_count > 0 then p_source end else audio_chapters_source end,
      audio_seconds = case when p_kind = 'audio' then coalesce(p_audio_seconds, audio_seconds) else audio_seconds end,
      audible_asin = case
        when p_kind = 'audio' and p_audible_asin is not null
          and not exists (select 1 from public.books x where x.audible_asin = p_audible_asin and x.id <> p_book)
        then p_audible_asin
        else audible_asin
      end,
      chapters_updated_at = now()
  where id = p_book;

  return v_count;
end;
$$;

revoke execute on function public.set_book_chapters(uuid, text, jsonb, text, int, text) from public, anon;
grant execute on function public.set_book_chapters(uuid, text, jsonb, text, int, text) to authenticated;

create unique index books_audible_asin_key on public.books (audible_asin) where audible_asin is not null;
