-- Reader marks on the account: the highlights, notes, bookmarks and saved words a reader
-- makes in the iPhone reader, kept with their account so they follow them to another
-- device and survive a lost phone. Until now they lived in a file on the phone only.
--
-- GROUND RULE: no book files. A mark holds a place in the book and, for a highlight or a
-- saved word, the short passage the reader chose (2,000 characters at most; a longer
-- highlight keeps its full range and the start of its text). 5,000 marks a book.
--
-- Private: only the reader sees or changes their marks. There is no policy for anyone
-- else and no sharing from this table; sharing a passage is what saved quotes are for.
--
-- How devices agree:
--   * The phone makes the id, so the same mark has the same id everywhere.
--   * updated_at is the reader's clock at the last change. A write older than the row
--     already here is skipped, so the latest change wins whichever order devices sync in.
--   * Removing a mark keeps the row as an empty marker (deleted_at set, text gone), so
--     other devices learn it was removed. There is no delete grant.
--   * synced_at is the server's clock at the last accepted write. A device asks for
--     everything accepted since it last asked (public.annotations_since).
--
-- A mark belongs to a book file by book_key (the file's own identifier, the same on every
-- device that opens that file). book_id is the catalog book that file is linked to in the
-- reader's library, when there is one: it is how the book page lists "Your highlights".

create table public.annotations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  book_key text not null,
  book_id uuid references public.books (id) on delete set null,
  kind text not null,
  -- Where it is: the chapter's place in the file's reading order, then characters into it.
  chapter_index integer not null,
  char_offset integer not null,
  length integer not null default 0,
  href text,
  color text,
  excerpt text not null default '',
  note text,
  chapter_title text,
  -- A saved word's sentence, and the book's title for lists across books.
  context text,
  book_title text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  synced_at timestamptz not null default now(),
  constraint annotations_book_key_length check (char_length(book_key) between 1 and 500),
  constraint annotations_kind check (kind in ('bookmark', 'highlight', 'note', 'word')),
  constraint annotations_place check (chapter_index >= 0 and char_offset >= 0 and length >= 0),
  constraint annotations_href_length check (href is null or char_length(href) <= 1000),
  constraint annotations_color check (color is null or color ~ '^[a-z]{1,20}$'),
  constraint annotations_excerpt_length check (char_length(excerpt) <= 2000),
  constraint annotations_note_length check (note is null or char_length(note) <= 2000),
  constraint annotations_chapter_title_length check (chapter_title is null or char_length(chapter_title) <= 300),
  constraint annotations_context_length check (context is null or char_length(context) <= 1000),
  constraint annotations_book_title_length check (book_title is null or char_length(book_title) <= 300)
);

-- What a device asks for: its reader's rows in the order they were accepted.
create index annotations_sync_idx on public.annotations (user_id, synced_at, id);
-- A book's marks, by file and by catalog book.
create index annotations_file_idx on public.annotations (user_id, book_key) where deleted_at is null;
create index annotations_book_idx on public.annotations (user_id, book_id) where deleted_at is null and book_id is not null;

comment on table public.annotations is
  'A reader''s own highlights, notes, bookmarks and saved words from the iPhone reader. Private to the reader. Removed marks stay as empty rows (deleted_at) so other devices learn of the removal.';

-- Each row, before it is written: the latest change wins, a removed mark holds no text,
-- and the server stamps when it accepted the write.
create function app.annotations_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if (new.user_id, new.book_key, new.kind) is distinct from (old.user_id, old.book_key, old.kind) then
      raise exception 'cannot move a mark' using errcode = '42501';
    end if;
    -- An older change than the one already here: leave the row as it is.
    if new.updated_at < old.updated_at then
      return null;
    end if;
    new.created_at := old.created_at;
  end if;

  -- A phone whose clock runs ahead can't pin a mark against every later change.
  if new.updated_at > now() + interval '1 day' then
    new.updated_at := now();
  end if;

  if new.deleted_at is not null then
    new.excerpt := '';
    new.note := null;
    new.context := null;
    new.chapter_title := null;
    new.book_title := null;
    new.href := null;
    new.color := null;
  end if;

  new.synced_at := now();
  return new;
end;
$$;

create trigger annotations_guard before insert or update on public.annotations
  for each row execute function app.annotations_guard();

-- Once per write, however many rows it carried: a book file holds 5,000 marks at most, and
-- a reader 100,000 rows in all (removed ones included).
create function app.annotations_limits()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
begin
  for v_user in select distinct n.user_id from added n loop
    if exists (
      select 1 from public.annotations a
      where a.user_id = v_user and a.deleted_at is null
        and a.book_key in (select n.book_key from added n where n.user_id = v_user)
      group by a.book_key having count(*) > 5000
    ) then
      raise exception 'A book can have 5,000 highlights, notes and bookmarks at most.' using errcode = '23514';
    end if;
    if (select count(*) from public.annotations a where a.user_id = v_user) > 100000 then
      raise exception 'This account has reached its limit for highlights, notes and bookmarks.' using errcode = '23514';
    end if;
  end loop;
  return null;
end;
$$;

create trigger annotations_limits after insert on public.annotations
  referencing new table as added
  for each statement execute function app.annotations_limits();

alter table public.annotations enable row level security;

create policy annotations_select_own on public.annotations for select to authenticated
  using (user_id = (select auth.uid()));
create policy annotations_insert_own on public.annotations for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy annotations_update_own on public.annotations for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

grant select, insert, update on public.annotations to authenticated;
grant all on public.annotations to service_role;

/**
 * What a device is missing: the reader's rows accepted after p_since, oldest first, removed
 * ones included. The first call of a round passes the last synced_at it saw (or nothing,
 * for everything) and gets rows from half a minute before it, in case a write was still
 * landing. For the next page, pass the last row's synced_at and id.
 */
create function public.annotations_since(p_since timestamptz default null, p_after uuid default null, p_limit integer default 500)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(jsonb_agg(to_jsonb(r) - 'user_id' order by r.synced_at, r.id), '[]'::jsonb)
  from (
    select a.* from public.annotations a
    where a.user_id = auth.uid()
      and (
        p_since is null
        or (p_after is null and a.synced_at > p_since - interval '30 seconds')
        or (p_after is not null and (a.synced_at, a.id) > (p_since, p_after))
      )
    order by a.synced_at, a.id
    limit least(greatest(coalesce(p_limit, 500), 1), 1000)
  ) r;
$$;

revoke all on function public.annotations_since(timestamptz, uuid, integer) from public;
grant execute on function public.annotations_since(timestamptz, uuid, integer) to authenticated;

/**
 * "Your highlights" on a book page: the reader's own highlights from this book (any edition
 * of it, from any file they linked to it), in book order, each with its note. Bookmarks and
 * saved words stay in the reader.
 */
create function public.my_book_marks(p_book uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with mine as (
    select a.* from public.annotations a
    where a.user_id = auth.uid() and a.deleted_at is null and a.book_id is not null
      and a.kind in ('highlight', 'note')
  ),
  editions as (
    select d.book_id from (select distinct m.book_id from mine m) d
    where d.book_id = p_book or app.book_key(d.book_id) = app.book_key(p_book)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', o.id,
    'kind', o.kind,
    'excerpt', o.excerpt,
    'note', o.note,
    'color', o.color,
    'chapter_title', o.chapter_title,
    'chapter_index', o.chapter_index,
    'created_at', o.created_at,
    'updated_at', o.updated_at
  ) order by o.chapter_index, o.char_offset, o.created_at), '[]'::jsonb)
  from (
    select m.* from mine m where m.book_id in (select book_id from editions)
    order by m.chapter_index, m.char_offset, m.created_at
    limit 1000
  ) o;
$$;

revoke all on function public.my_book_marks(uuid) from public;
grant execute on function public.my_book_marks(uuid) to authenticated;
