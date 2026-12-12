-- Discover, round two: taste setup, "Not now", and friends on every card.
--
-- * reader_tastes: the reader's "Tune your picks" answers: favourite genres, genres to
--   avoid, a length limit, and a few books they've loved (kept here, not on their shelf,
--   so they don't touch stats or goals).
-- * discovery_dismissals.until: "Not now" hides a suggestion for a month; null still
--   means "Not for me" for good.
-- * people_signals(): which friends and clubmates want or loved each book, so any
--   suggestion can say "Sam wants to read this too". Same privacy rule as their shelves.

create table public.reader_tastes (
  user_id uuid primary key references public.profiles (id) on delete cascade default auth.uid(),
  genres text[] not null default '{}',
  avoid_genres text[] not null default '{}',
  -- Skip books longer than this many pages (null: any length).
  max_pages int,
  -- [{ "title", "authors", "openLibraryId", "coverUrl" }]: seeds for "Because you loved".
  loved jsonb not null default '[]',
  updated_at timestamptz not null default now(),
  constraint reader_tastes_genres check (cardinality(genres) <= 12 and genres <@ app.genre_slugs()),
  constraint reader_tastes_avoid check (cardinality(avoid_genres) <= 12 and avoid_genres <@ app.genre_slugs()),
  constraint reader_tastes_pages check (max_pages is null or max_pages between 100 and 3000),
  constraint reader_tastes_loved check (jsonb_typeof(loved) = 'array' and jsonb_array_length(loved) <= 12 and octet_length(loved::text) <= 12000)
);

create trigger reader_tastes_touch before update on public.reader_tastes
  for each row execute function app.touch_updated_at();

alter table public.reader_tastes enable row level security;

create policy reader_tastes_select_own on public.reader_tastes for select to authenticated using (user_id = auth.uid());
create policy reader_tastes_insert_own on public.reader_tastes for insert to authenticated with check (user_id = auth.uid());
create policy reader_tastes_update_own on public.reader_tastes for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy reader_tastes_delete_own on public.reader_tastes for delete to authenticated using (user_id = auth.uid());

grant select, insert, update, delete on public.reader_tastes to authenticated;
grant all on public.reader_tastes to service_role;

-- "Not now": hidden until this time. Null keeps the old meaning, hidden for good.
alter table public.discovery_dismissals add column until timestamptz;
grant update on public.discovery_dismissals to authenticated;
create policy discovery_dismissals_update_own on public.discovery_dismissals for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create or replace function app.my_known_keys()
returns table (k text)
language sql
stable
security definer
set search_path = ''
as $$
  select app.book_work_key(b.open_library_id)
  from public.user_books ub join public.books b on b.id = ub.book_id
  where ub.user_id = auth.uid() and b.open_library_id is not null
  union
  select 'tx:' || app.book_title_key(b.title, b.authors)
  from public.user_books ub join public.books b on b.id = ub.book_id
  where ub.user_id = auth.uid()
  union
  select d.item_key from public.discovery_dismissals d
  where d.user_id = auth.uid() and (d.until is null or d.until > now());
$$;

-- ---------------------------------------------------------------------------
-- Friends and clubmates on every card
-- ---------------------------------------------------------------------------

create function public.people_signals()
returns table (
  match_key text,
  title_key text,
  wants jsonb,
  loved jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  with rows as (
    select ub.user_id, ub.status, ub.rating,
      app.book_match_key(b.open_library_id, b.title, b.authors) as k,
      'tx:' || app.book_title_key(b.title, b.authors) as tk
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where auth.uid() is not null
      and ub.user_id <> auth.uid()
      and (ub.status = 'want_to_read' or ub.rating >= 8)
      and (app.are_friends(auth.uid(), ub.user_id) or app.shares_club(auth.uid(), ub.user_id))
      and ub.user_id in (select app.visible_readers())
  )
  select r.k, min(r.tk),
    coalesce(jsonb_agg(distinct jsonb_build_object('username', p.username, 'display_name', p.display_name))
      filter (where r.status = 'want_to_read'), '[]'),
    coalesce(jsonb_agg(distinct jsonb_build_object('username', p.username, 'display_name', p.display_name, 'rating', r.rating))
      filter (where r.rating >= 8), '[]')
  from rows r
  join public.profiles p on p.id = r.user_id
  group by r.k
  limit 2000;
$$;

revoke execute on function public.people_signals() from public, anon;
grant execute on function public.people_signals() to authenticated;
