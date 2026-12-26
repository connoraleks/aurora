-- Your exact place in a book file, on every device. progress_events holds a percent, which is
-- what the shelf, clubs and spoiler gates go by, and a percent of a long book is several pages.
-- This holds the page itself: the chapter and how far into it, or a comic's page number.
--
-- GROUND RULE: no book files, and no words from one. A place is numbers and the chapter's file
-- name inside the book.
--
-- Private: only the reader sees or changes their places. Nothing here moves a shelf, a race or
-- a spoiler gate; those still follow progress_events alone.
--
-- One row for each book file (book_key, the same on every device that opens the file, as in
-- annotations). updated_at is the device's clock when the reader was there; a write older than
-- the row already here is skipped, so the place read last wins whichever order devices send in.

create table public.reading_places (
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  book_key text not null,
  -- An ebook: the chapter's place in the file's reading order, then characters into it.
  chapter_index integer,
  char_offset integer,
  href text,
  -- A comic: the page, counted from 0.
  page integer,
  -- How far that is, for a copy of the book the exact place doesn't fit.
  percent numeric(5, 2) not null,
  updated_at timestamptz not null default now(),
  synced_at timestamptz not null default now(),
  primary key (user_id, book_key),
  constraint reading_places_book_key_length check (char_length(book_key) between 1 and 500),
  constraint reading_places_href_length check (href is null or char_length(href) <= 1000),
  constraint reading_places_percent check (percent between 0 and 100),
  constraint reading_places_place check (
    (page is not null and page >= 0 and chapter_index is null and char_offset is null)
    or (page is null and chapter_index >= 0 and char_offset >= 0 and chapter_index is not null and char_offset is not null)
  )
);

create index reading_places_sync_idx on public.reading_places (user_id, synced_at);

comment on table public.reading_places is
  'A reader''s own exact place in each ebook or comic file they read in the iPhone app. Private to the reader; the shelf and spoiler gates use progress_events, never this.';

create function app.reading_places_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if (new.user_id, new.book_key) is distinct from (old.user_id, old.book_key) then
      raise exception 'cannot move a place' using errcode = '42501';
    end if;
    -- Read earlier than the place already here: leave the row as it is.
    if new.updated_at < old.updated_at then
      return null;
    end if;
  elsif (select count(*) from public.reading_places p where p.user_id = new.user_id) >= 20000 then
    raise exception 'This account has reached its limit for saved places.' using errcode = '23514';
  end if;

  -- A device whose clock runs ahead can't pin a place against every later one.
  if new.updated_at > now() + interval '1 day' then
    new.updated_at := now();
  end if;
  new.synced_at := now();
  return new;
end;
$$;

create trigger reading_places_guard before insert or update on public.reading_places
  for each row execute function app.reading_places_guard();

alter table public.reading_places enable row level security;

create policy reading_places_select_own on public.reading_places for select to authenticated
  using (user_id = (select auth.uid()));
create policy reading_places_insert_own on public.reading_places for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy reading_places_update_own on public.reading_places for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

grant select, insert, update on public.reading_places to authenticated;
grant all on public.reading_places to service_role;
