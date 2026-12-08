-- People: profiles, friendships, blocks.

-- ---------------------------------------------------------------------------
-- Profiles (one per auth user, created automatically on sign-up)
-- ---------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null,
  display_name text not null,
  avatar_url text,
  bio text,
  -- App Store guideline 1.2: users can filter objectionable text. On by default.
  filter_profanity boolean not null default true,
  onboarded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_username_format check (username ~ '^[a-z0-9_]{3,24}$'),
  constraint profiles_display_name_length check (char_length(display_name) between 1 and 60),
  constraint profiles_bio_length check (bio is null or char_length(bio) <= 500)
);

create unique index profiles_username_key on public.profiles (username);

create trigger profiles_touch before update on public.profiles
  for each row execute function app.touch_updated_at();

-- Build a provisional, unique username from the sign-up email or metadata.
-- The user picks their real one during onboarding.
create function app.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  base text;
  candidate text;
  display text;
begin
  base := lower(coalesce(new.raw_user_meta_data ->> 'username', split_part(coalesce(new.email, ''), '@', 1)));
  base := regexp_replace(base, '[^a-z0-9_]', '', 'g');
  if char_length(base) < 3 then
    base := 'reader';
  end if;
  base := left(base, 18);

  candidate := base;
  while exists (select 1 from public.profiles p where p.username = candidate) loop
    candidate := base || '_' || lpad((floor(random() * 100000))::int::text, 5, '0');
  end loop;

  display := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
    split_part(coalesce(new.email, 'Reader'), '@', 1)
  );

  insert into public.profiles (id, username, display_name)
  values (new.id, candidate, left(display, 60));
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function app.handle_new_user();

-- ---------------------------------------------------------------------------
-- Blocks. A block hides both people from each other everywhere (enforced by RLS).
-- ---------------------------------------------------------------------------

create table public.blocks (
  blocker_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint blocks_not_self check (blocker_id <> blocked_id)
);

create index blocks_blocked_idx on public.blocks (blocked_id);

create function app.is_blocked_pair(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.blocks
    where (blocker_id = a and blocked_id = b) or (blocker_id = b and blocked_id = a)
  );
$$;

-- ---------------------------------------------------------------------------
-- Friendships. One row per pair, whichever direction it was requested in.
-- ---------------------------------------------------------------------------

create table public.friendships (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  addressee_id uuid not null references public.profiles (id) on delete cascade,
  status public.friendship_status not null default 'pending',
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  constraint friendships_not_self check (requester_id <> addressee_id)
);

create unique index friendships_pair_key
  on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));
create index friendships_addressee_idx on public.friendships (addressee_id);

create function app.are_friends(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.friendships
    where status = 'accepted'
      and least(requester_id, addressee_id) = least(a, b)
      and greatest(requester_id, addressee_id) = greatest(a, b)
  );
$$;

-- Only the addressee may accept, and only the status/responded_at may change.
create function app.friendships_guard_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.requester_id <> old.requester_id or new.addressee_id <> old.addressee_id then
    raise exception 'friendship participants cannot change';
  end if;
  if new.status = 'accepted' and old.status = 'pending' then
    new.responded_at := now();
  end if;
  return new;
end;
$$;

create trigger friendships_guard before update on public.friendships
  for each row execute function app.friendships_guard_update();

-- Blocking someone ends any friendship or pending request between the two.
create function app.blocks_end_friendship()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.friendships
  where least(requester_id, addressee_id) = least(new.blocker_id, new.blocked_id)
    and greatest(requester_id, addressee_id) = greatest(new.blocker_id, new.blocked_id);
  return new;
end;
$$;

create trigger blocks_end_friendship after insert on public.blocks
  for each row execute function app.blocks_end_friendship();

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.blocks enable row level security;
alter table public.friendships enable row level security;

-- Profiles are visible to signed-in users, except across a block.
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or not app.is_blocked_pair(auth.uid(), id));

create policy profiles_update_self on public.profiles for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- Only the blocker sees their block list. The blocked person is never told.
create policy blocks_select_own on public.blocks for select to authenticated
  using (blocker_id = auth.uid());
create policy blocks_insert_own on public.blocks for insert to authenticated
  with check (blocker_id = auth.uid());
create policy blocks_delete_own on public.blocks for delete to authenticated
  using (blocker_id = auth.uid());

create policy friendships_select_party on public.friendships for select to authenticated
  using (auth.uid() in (requester_id, addressee_id));

create policy friendships_request on public.friendships for insert to authenticated
  with check (
    requester_id = auth.uid()
    and status = 'pending'
    and not app.is_blocked_pair(requester_id, addressee_id)
  );

create policy friendships_accept on public.friendships for update to authenticated
  using (addressee_id = auth.uid() and status = 'pending')
  with check (addressee_id = auth.uid());

-- Either side can decline, cancel or unfriend.
create policy friendships_delete_party on public.friendships for delete to authenticated
  using (auth.uid() in (requester_id, addressee_id));

-- Clients may only edit these profile columns.
revoke update on public.profiles from authenticated;
grant update (username, display_name, avatar_url, bio, filter_profanity, onboarded_at)
  on public.profiles to authenticated;
