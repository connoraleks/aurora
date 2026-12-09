-- Account settings: personal preferences, privacy, profile photos, and account deletion.
--
-- Preferences live in their own owner-only table (profiles are readable by every signed-in
-- user, settings aren't). A missing row means "all defaults", so nothing has to be backfilled
-- and the helpers below coalesce to the same defaults.

-- ---------------------------------------------------------------------------
-- Profile additions (public, like the rest of the profile)
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column favorite_genres text[] not null default '{}',
  add constraint profiles_favorite_genres check (
    cardinality(favorite_genres) <= 12
    and array_position(favorite_genres, null) is null
  );

-- Genre tags are short; checked per element in a trigger because CHECK can't loop.
create function app.profiles_check_genres()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if exists (select 1 from unnest(new.favorite_genres) g where char_length(g) not between 1 and 32) then
    raise exception 'Each genre must be 1 to 32 characters' using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger profiles_check_genres before insert or update of favorite_genres on public.profiles
  for each row execute function app.profiles_check_genres();

grant update (favorite_genres) on public.profiles to authenticated;

-- ---------------------------------------------------------------------------
-- Settings (one row per user, only they can see it)
-- ---------------------------------------------------------------------------

create table public.user_settings (
  user_id uuid primary key references public.profiles (id) on delete cascade default auth.uid(),
  -- Appearance, synced so the website and the iPhone app match.
  theme text not null default 'night',
  backdrop_style text not null default 'cover',
  backdrop_intensity smallint not null default 100,
  -- Reading defaults for new books on the shelf.
  default_format public.reading_format,
  progress_unit text not null default 'page',
  default_spoiler_shield boolean not null default true,
  -- Privacy.
  shelf_visibility text not null default 'friends_and_clubs',
  friend_requests_from text not null default 'everyone',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint user_settings_theme check (theme in ('night', 'paper', 'system')),
  constraint user_settings_backdrop_style check (backdrop_style in ('cover', 'calm', 'plain')),
  constraint user_settings_backdrop_intensity check (backdrop_intensity between 0 and 150),
  constraint user_settings_progress_unit check (progress_unit in ('page', 'percent')),
  constraint user_settings_shelf_visibility check (shelf_visibility in ('everyone', 'friends_and_clubs', 'friends', 'only_me')),
  constraint user_settings_friend_requests check (friend_requests_from in ('everyone', 'clubmates', 'nobody'))
);

create trigger user_settings_touch before update on public.user_settings
  for each row execute function app.touch_updated_at();

alter table public.user_settings enable row level security;

create policy user_settings_select_own on public.user_settings for select to authenticated
  using (user_id = auth.uid());
create policy user_settings_insert_own on public.user_settings for insert to authenticated
  with check (user_id = auth.uid());
create policy user_settings_update_own on public.user_settings for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Supabase no longer grants table access to the API roles automatically.
grant select, insert, update on public.user_settings to authenticated;
grant all on public.user_settings to service_role;

-- ---------------------------------------------------------------------------
-- Privacy: who can see your shelf, progress, goals and reviews
-- ---------------------------------------------------------------------------

create function app.shelf_visibility(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select s.shelf_visibility from public.user_settings s where s.user_id = p_user), 'friends_and_clubs');
$$;

-- Same signature as before, so every policy that uses it (user_books, progress_events,
-- reading_goals) follows the reader's choice. Blocks always win.
create or replace function app.can_see_reader(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user = auth.uid()
    or (
      auth.uid() is not null
      and not app.is_blocked_pair(auth.uid(), p_user)
      and case app.shelf_visibility(p_user)
        when 'everyone' then true
        when 'friends_and_clubs' then app.are_friends(auth.uid(), p_user) or app.shares_club(auth.uid(), p_user)
        when 'friends' then app.are_friends(auth.uid(), p_user)
        else false
      end
    );
$$;

-- ---------------------------------------------------------------------------
-- Privacy: who can send you friend requests
-- ---------------------------------------------------------------------------

create function app.accepts_friend_request(p_from uuid, p_to uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case coalesce((select s.friend_requests_from from public.user_settings s where s.user_id = p_to), 'everyone')
    when 'everyone' then true
    when 'clubmates' then app.shares_club(p_from, p_to)
    else false
  end;
$$;

drop policy friendships_request on public.friendships;
create policy friendships_request on public.friendships for insert to authenticated
  with check (
    requester_id = auth.uid()
    and status = 'pending'
    and not app.is_blocked_pair(requester_id, addressee_id)
    and app.accepts_friend_request(requester_id, addressee_id)
  );

-- What the viewer may do on someone's profile page, so the UI can explain an empty shelf
-- or a missing "Add friend" button without exposing the other person's settings.
create function public.profile_access(p_user uuid)
returns table (can_see_shelf boolean, accepts_friend_requests boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select app.can_see_reader(p_user), app.accepts_friend_request(auth.uid(), p_user)
  where auth.uid() is not null;
$$;

revoke all on function public.profile_access(uuid) from public, anon;
grant execute on function public.profile_access(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Reading defaults: new shelf entries take the reader's default format and spoiler shield
-- ---------------------------------------------------------------------------

create function app.user_books_defaults()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  prefs public.user_settings;
begin
  select * into prefs from public.user_settings where user_id = new.user_id;
  if found then
    new.format := coalesce(new.format, prefs.default_format);
    if not prefs.default_spoiler_shield then
      new.spoiler_shield := false;
    end if;
  end if;
  return new;
end;
$$;

create trigger user_books_defaults before insert on public.user_books
  for each row execute function app.user_books_defaults();

-- ---------------------------------------------------------------------------
-- Profile photos (Supabase Storage). Public bucket so <img> works without signed URLs;
-- each user can only write inside their own folder: avatars/<user id>/...
-- Skipped where there's no storage schema (the plain-Postgres test shim).
-- ---------------------------------------------------------------------------

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('avatars', 'avatars', true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
    on conflict (id) do update
      set public = excluded.public,
          file_size_limit = excluded.file_size_limit,
          allowed_mime_types = excluded.allowed_mime_types;

    execute $p$
      create policy avatars_insert_own on storage.objects for insert to authenticated
        with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
    $p$;
    execute $p$
      create policy avatars_update_own on storage.objects for update to authenticated
        using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
        with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
    $p$;
    execute $p$
      create policy avatars_delete_own on storage.objects for delete to authenticated
        using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
    $p$;
    -- Listing your own folder (to clean up old photos). Public URLs don't need this.
    execute $p$
      create policy avatars_select_own on storage.objects for select to authenticated
        using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
    $p$;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Account deletion (App Store guideline 5.1.1(v))
--
-- Deletes the auth user; everything personal cascades from profiles (shelf, progress,
-- goals, settings, friendships, blocks, RSVPs, ballots, memberships). Comments and clubs the
-- person created stay for everyone else, with the author shown as a deleted account.
-- Clubs they own pass to the longest-standing admin, else member; a club with nobody else
-- in it is deleted. Profile photos are removed by the client through the Storage API first
-- (Supabase doesn't allow deleting storage objects with SQL).
-- ---------------------------------------------------------------------------

-- Same guard as before, plus: let the account-deletion cascade clear author_id / hidden_by.
create or replace function app.comments_guard_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_is_author boolean := old.author_id = auth.uid();
  v_is_admin boolean := app.is_club_admin(old.club_id);
begin
  if auth.uid() is null then
    return new; -- service role / maintenance
  end if;

  -- delete_my_account(): the author's (or hiding admin's) profile is going away and the
  -- foreign keys are clearing it. Let exactly that through.
  if current_setting('app.deleting_account', true) = auth.uid()::text
     and (new.author_id is null and old.author_id = auth.uid()
          or new.hidden_by is null and old.hidden_by = auth.uid()) then
    return new;
  end if;

  if (new.club_book_id, new.club_id, new.book_id, new.author_id, new.parent_id, new.created_at)
     is distinct from (old.club_book_id, old.club_id, old.book_id, old.author_id, old.parent_id, old.created_at) then
    raise exception 'cannot move a comment' using errcode = '42501';
  end if;

  if (new.hidden_at, new.hidden_by) is distinct from (old.hidden_at, old.hidden_by) then
    if not v_is_admin then
      raise exception 'only club admins can hide comments' using errcode = '42501';
    end if;
    new.hidden_by := case when new.hidden_at is null then null else auth.uid() end;
  end if;

  if (new.body, new.anchor_percent, new.anchor_label, new.deleted_at)
     is distinct from (old.body, old.anchor_percent, old.anchor_label, old.deleted_at) then
    if not v_is_author then
      raise exception 'only the author can edit a comment' using errcode = '42501';
    end if;
    if old.deleted_at is not null then
      raise exception 'comment was deleted' using errcode = '42501';
    end if;
    if new.deleted_at is not null then
      new.body := '';
    elsif new.body is distinct from old.body then
      new.edited_at := now();
    end if;
    -- Editing can only make a comment more hidden, never leak it earlier.
    new.anchor_percent := greatest(new.anchor_percent, old.anchor_percent);
  end if;

  return new;
end;
$$;

create function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  owned record;
  heir uuid;
begin
  if me is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  for owned in select club_id from public.club_memberships where user_id = me and role = 'owner' loop
    select m.user_id into heir
    from public.club_memberships m
    where m.club_id = owned.club_id and m.user_id <> me
    order by (m.role = 'admin') desc, m.joined_at
    limit 1;

    if heir is null then
      delete from public.clubs where id = owned.club_id;
    else
      -- Step down first: there can only be one owner at a time.
      update public.club_memberships set role = 'member' where club_id = owned.club_id and user_id = me;
      update public.club_memberships set role = 'owner' where club_id = owned.club_id and user_id = heir;
    end if;
  end loop;

  perform set_config('app.deleting_account', me::text, true);
  delete from auth.users where id = me;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
