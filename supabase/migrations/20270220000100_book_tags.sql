-- Personal book tags: a reader's own short labels on a copy in their library ("comfort read",
-- "borrowed from Mom", "beach"). They are private: only the reader sees or changes them, so
-- they live in their own table (a column on user_books would be read by everyone who can see
-- the library). A copy holds up to 10 tags of up to 24 characters; a tag is one trimmed line
-- with no commas, and a copy can't carry the same tag twice, whatever its capitals.

create table public.book_tags (
  user_book_id uuid not null references public.user_books (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  tag text not null,
  created_at timestamptz not null default now(),
  primary key (user_book_id, tag),
  constraint book_tags_tag check (
    char_length(tag) between 1 and 24 and tag = btrim(tag) and tag !~ '[\n\r\t,]' and tag !~ '  '
  )
);

create unique index book_tags_once on public.book_tags (user_book_id, lower(tag));
create index book_tags_reader on public.book_tags (user_id);

comment on table public.book_tags is
  'A reader''s own private tags on a copy in their library. Up to 10 a copy, 24 characters each.';

-- Tidies a new tag (runs of spaces become one, trimmed) and keeps a copy to 10 tags.
create function app.book_tags_tidy()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.tag := btrim(regexp_replace(new.tag, '\s+', ' ', 'g'));
  if not exists (select 1 from public.user_books ub where ub.id = new.user_book_id and ub.user_id = new.user_id) then
    raise exception 'Tag a book in your own library' using errcode = '23514';
  end if;
  if (select count(*) from public.book_tags t where t.user_book_id = new.user_book_id) >= 10 then
    raise exception 'A book can have up to 10 tags' using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger book_tags_tidy before insert on public.book_tags
  for each row execute function app.book_tags_tidy();

alter table public.book_tags enable row level security;

create policy book_tags_select_own on public.book_tags for select to authenticated
  using (user_id = (select auth.uid()));
create policy book_tags_insert_own on public.book_tags for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy book_tags_delete_own on public.book_tags for delete to authenticated
  using (user_id = (select auth.uid()));

grant select, insert, delete on public.book_tags to authenticated;
grant all on public.book_tags to service_role;

-- Every tag in your library in one answer: {"<copy id>": ["comfort read", "beach"], ...},
-- each copy's tags in the order they were added. One row, so a big library isn't cut short
-- by the Data API's row limit.
create function public.my_book_tags()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(t.user_book_id, t.tags), '{}'::jsonb)
  from (
    select bt.user_book_id, jsonb_agg(bt.tag order by bt.created_at, bt.tag) as tags
    from public.book_tags bt
    where bt.user_id = auth.uid()
    group by bt.user_book_id
  ) t;
$$;

revoke all on function public.my_book_tags() from public;
grant execute on function public.my_book_tags() to authenticated;
