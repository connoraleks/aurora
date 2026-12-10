-- Custom shelves ("Favorites", "Cozy fantasy"): a reader's own named groups of the books
-- on their shelf. A book can sit on several. Shown in the app as "Shelves".
--
-- Visible to the same people who can see the reader's shelf (app.can_see_reader follows
-- their shelf_visibility setting and blocks). Only the owner can change them, and only
-- with their own shelf entries.

create table public.collections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  name text not null,
  description text,
  position int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint collections_name check (char_length(btrim(name)) between 1 and 60),
  constraint collections_description check (description is null or char_length(description) <= 300)
);

create unique index collections_user_name on public.collections (user_id, lower(btrim(name)));
create index collections_user on public.collections (user_id, position);

create trigger collections_touch before update on public.collections
  for each row execute function app.touch_updated_at();

create table public.collection_books (
  collection_id uuid not null references public.collections (id) on delete cascade,
  user_book_id uuid not null references public.user_books (id) on delete cascade,
  position int not null default 0,
  added_at timestamptz not null default now(),
  primary key (collection_id, user_book_id)
);

create index collection_books_user_book on public.collection_books (user_book_id);

-- Keeps the number of shelves sane.
create function app.collections_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.collections c where c.user_id = new.user_id) >= 100 then
    raise exception 'You can have up to 100 shelves.';
  end if;
  return new;
end;
$$;

create trigger collections_limit before insert on public.collections
  for each row execute function app.collections_limit();

alter table public.collections enable row level security;
alter table public.collection_books enable row level security;

create policy collections_select on public.collections for select to authenticated
  using (app.can_see_reader(user_id));
create policy collections_insert_own on public.collections for insert to authenticated
  with check (user_id = auth.uid());
create policy collections_update_own on public.collections for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy collections_delete_own on public.collections for delete to authenticated
  using (user_id = auth.uid());

create policy collection_books_select on public.collection_books for select to authenticated
  using (exists (
    select 1 from public.collections c
    where c.id = collection_id and app.can_see_reader(c.user_id)
  ));
-- Both the shelf and the book must be the reader's own.
create policy collection_books_insert_own on public.collection_books for insert to authenticated
  with check (
    exists (select 1 from public.collections c where c.id = collection_id and c.user_id = auth.uid())
    and exists (select 1 from public.user_books ub where ub.id = user_book_id and ub.user_id = auth.uid())
  );
create policy collection_books_update_own on public.collection_books for update to authenticated
  using (exists (select 1 from public.collections c where c.id = collection_id and c.user_id = auth.uid()))
  with check (exists (select 1 from public.collections c where c.id = collection_id and c.user_id = auth.uid()));
create policy collection_books_delete_own on public.collection_books for delete to authenticated
  using (exists (select 1 from public.collections c where c.id = collection_id and c.user_id = auth.uid()));

-- Supabase no longer grants table access to the API roles automatically.
grant select, insert, update, delete on public.collections to authenticated;
grant select, insert, update, delete on public.collection_books to authenticated;
grant all on public.collections to service_role;
grant all on public.collection_books to service_role;
