-- Books (metadata only), personal shelves, progress events in any format, and club reads.
--
-- GROUND RULE: no book files, ever. There is deliberately no column for a file path,
-- download URL or storage object. Reading in-app (phase 2) keeps files on the reader's
-- own device or iCloud and reports only positions back here.

create table public.books (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  subtitle text,
  authors text[] not null default '{}',
  description text,
  cover_url text,
  published_year int,
  page_count int,
  isbn13 text,
  google_books_id text,
  open_library_id text,
  hardcover_id text,
  created_by uuid references public.profiles (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  constraint books_title_length check (char_length(trim(title)) between 1 and 500),
  constraint books_isbn13_format check (isbn13 is null or isbn13 ~ '^[0-9]{13}$'),
  constraint books_page_count check (page_count is null or page_count > 0),
  constraint books_cover_https check (cover_url is null or cover_url ~ '^https://')
);

create unique index books_isbn13_key on public.books (isbn13) where isbn13 is not null;
create unique index books_google_key on public.books (google_books_id) where google_books_id is not null;
create unique index books_open_library_key on public.books (open_library_id) where open_library_id is not null;
create unique index books_hardcover_key on public.books (hardcover_id) where hardcover_id is not null;
create index books_title_idx on public.books using gin (to_tsvector('simple', title));

-- ---------------------------------------------------------------------------
-- Shelf: one row per reader per book.
-- ---------------------------------------------------------------------------

create table public.user_books (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  book_id uuid not null references public.books (id) on delete cascade,
  status public.shelf_status not null default 'want_to_read',
  format public.reading_format,
  -- Size of the reader's own copy, so progress converts to a percent.
  total_pages int,
  total_seconds int,
  -- Latest position as a percent of the book, maintained from progress_events.
  -- This is what spoiler gating compares against.
  progress_percent numeric(5, 2) not null default 0,
  -- When on (default), discussion past your position stays hidden.
  spoiler_shield boolean not null default true,
  started_on date,
  finished_on date,
  rating smallint,
  source public.reading_source not null default 'manual',
  external_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint user_books_unique unique (user_id, book_id),
  constraint user_books_percent check (progress_percent between 0 and 100),
  constraint user_books_rating check (rating is null or rating between 1 and 10),
  constraint user_books_totals check (
    (total_pages is null or total_pages > 0) and (total_seconds is null or total_seconds > 0)
  ),
  constraint user_books_dates check (finished_on is null or started_on is null or finished_on >= started_on)
);

create index user_books_book_idx on public.user_books (book_id);

create trigger user_books_touch before update on public.user_books
  for each row execute function app.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Progress events: an append-only log. Works for pages, percent or audio time.
-- ---------------------------------------------------------------------------

create table public.progress_events (
  id bigint generated always as identity primary key,
  user_book_id uuid not null references public.user_books (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  book_id uuid not null references public.books (id) on delete cascade,
  format public.reading_format not null,
  percent numeric(5, 2) not null,
  page int,
  position_seconds int,
  chapter_label text,
  note text,
  source public.reading_source not null default 'manual',
  created_at timestamptz not null default now(),
  constraint progress_percent_range check (percent between 0 and 100),
  constraint progress_page check (page is null or page >= 0),
  constraint progress_seconds check (position_seconds is null or position_seconds >= 0),
  constraint progress_note_length check (note is null or char_length(note) <= 1000),
  constraint progress_chapter_length check (chapter_label is null or char_length(chapter_label) <= 200)
);

create index progress_events_user_book_idx on public.progress_events (user_book_id, created_at desc);

-- Fill user_id/book_id from the shelf row, so the client can't mismatch them.
create function app.progress_events_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shelf public.user_books%rowtype;
begin
  select * into v_shelf from public.user_books where id = new.user_book_id;
  if not found or v_shelf.user_id <> auth.uid() then
    raise exception 'not your shelf entry' using errcode = '42501';
  end if;
  new.user_id := v_shelf.user_id;
  new.book_id := v_shelf.book_id;
  return new;
end;
$$;

create trigger progress_events_fill before insert on public.progress_events
  for each row execute function app.progress_events_fill();

-- Latest event becomes the shelf position, and moves status along.
create function app.progress_events_apply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.user_books ub
  set progress_percent = new.percent,
      format = coalesce(ub.format, new.format),
      status = case
        when new.percent >= 100 then 'finished'::public.shelf_status
        when ub.status in ('want_to_read', 'finished', 'did_not_finish') then 'reading'::public.shelf_status
        else ub.status
      end,
      started_on = coalesce(ub.started_on, (new.created_at at time zone 'utc')::date),
      finished_on = case
        when new.percent >= 100 then coalesce(ub.finished_on, (new.created_at at time zone 'utc')::date)
        else null
      end
  where ub.id = new.user_book_id;
  return new;
end;
$$;

create trigger progress_events_apply after insert on public.progress_events
  for each row execute function app.progress_events_apply();

-- The signed-in reader's position in a book, for spoiler gating.
-- Returns 100 when the shield is off or the book is finished.
create function app.viewer_position(p_book uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select case
        when not ub.spoiler_shield or ub.status = 'finished' then 100
        else ub.progress_percent
      end
      from public.user_books ub
      where ub.user_id = auth.uid() and ub.book_id = p_book
    ),
    0
  );
$$;

-- ---------------------------------------------------------------------------
-- Club reads
-- ---------------------------------------------------------------------------

create table public.club_books (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  status public.club_book_status not null default 'upcoming',
  start_on date,
  finish_by date,
  added_by uuid references public.profiles (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  constraint club_books_unique unique (club_id, book_id),
  constraint club_books_dates check (finish_by is null or start_on is null or finish_by >= start_on)
);

create index club_books_club_status_idx on public.club_books (club_id, status);

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.books enable row level security;
alter table public.user_books enable row level security;
alter table public.progress_events enable row level security;
alter table public.club_books enable row level security;

-- The catalog is shared metadata. Anyone signed in can read it and add to it.
-- Corrections go through the service role, not clients.
create policy books_select on public.books for select to authenticated using (true);
create policy books_insert on public.books for insert to authenticated
  with check (created_by = auth.uid());

-- Shelves are visible to yourself, friends and clubmates, never across a block.
create function app.can_see_reader(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user = auth.uid()
    or (
      not app.is_blocked_pair(auth.uid(), p_user)
      and (app.are_friends(auth.uid(), p_user) or app.shares_club(auth.uid(), p_user))
    );
$$;

create policy user_books_select on public.user_books for select to authenticated
  using (app.can_see_reader(user_id));
create policy user_books_insert_own on public.user_books for insert to authenticated
  with check (user_id = auth.uid());
create policy user_books_update_own on public.user_books for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy user_books_delete_own on public.user_books for delete to authenticated
  using (user_id = auth.uid());

create policy progress_select on public.progress_events for select to authenticated
  using (app.can_see_reader(user_id));
create policy progress_insert_own on public.progress_events for insert to authenticated
  with check (user_id = auth.uid());
create policy progress_delete_own on public.progress_events for delete to authenticated
  using (user_id = auth.uid());

create policy club_books_select on public.club_books for select to authenticated
  using (app.is_club_member(club_id));
create policy club_books_insert_admin on public.club_books for insert to authenticated
  with check (app.is_club_admin(club_id));
create policy club_books_update_admin on public.club_books for update to authenticated
  using (app.is_club_admin(club_id)) with check (app.is_club_admin(club_id));
create policy club_books_delete_admin on public.club_books for delete to authenticated
  using (app.is_club_admin(club_id));
