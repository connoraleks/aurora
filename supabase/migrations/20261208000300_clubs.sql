-- Clubs: private groups with per-club roles and expiring invites.
-- Roles are always checked against club_memberships at query time, never cached in a session.

create table public.clubs (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text,
  avatar_url text,
  created_by uuid references public.profiles (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint clubs_name_length check (char_length(trim(name)) between 1 and 80),
  constraint clubs_description_length check (description is null or char_length(description) <= 1000)
);

create trigger clubs_touch before update on public.clubs
  for each row execute function app.touch_updated_at();

create table public.club_memberships (
  club_id uuid not null references public.clubs (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role public.club_role not null default 'member',
  joined_at timestamptz not null default now(),
  primary key (club_id, user_id)
);

create index club_memberships_user_idx on public.club_memberships (user_id);
-- Exactly one owner per club.
create unique index club_memberships_one_owner on public.club_memberships (club_id) where role = 'owner';

create table public.club_invites (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  code text not null default app.random_code(10),
  role public.club_role not null default 'member',
  max_uses int default 25,
  use_count int not null default 0,
  expires_at timestamptz not null default now() + interval '7 days',
  revoked_at timestamptz,
  created_by uuid references public.profiles (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  constraint club_invites_not_owner check (role <> 'owner'),
  constraint club_invites_max_uses check (max_uses is null or max_uses between 1 and 500),
  constraint club_invites_expiry check (expires_at <= created_at + interval '90 days')
);

create unique index club_invites_code_key on public.club_invites (code);
create index club_invites_club_idx on public.club_invites (club_id);

-- ---------------------------------------------------------------------------
-- Membership helpers (used by RLS everywhere)
-- ---------------------------------------------------------------------------

create function app.club_role_of(p_club uuid, p_user uuid default auth.uid())
returns public.club_role
language sql
stable
security definer
set search_path = ''
as $$
  select role from public.club_memberships where club_id = p_club and user_id = p_user;
$$;

create function app.is_club_member(p_club uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.club_memberships where club_id = p_club and user_id = auth.uid()
  );
$$;

create function app.is_club_admin(p_club uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.club_memberships
    where club_id = p_club and user_id = auth.uid() and role in ('owner', 'admin')
  );
$$;

create function app.shares_club(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.club_memberships m1
    join public.club_memberships m2 on m2.club_id = m1.club_id
    where m1.user_id = a and m2.user_id = b
  );
$$;

-- Whoever creates a club owns it.
create function app.clubs_add_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.club_memberships (club_id, user_id, role)
  values (new.id, new.created_by, 'owner');
  return new;
end;
$$;

create trigger clubs_add_owner after insert on public.clubs
  for each row execute function app.clubs_add_owner();

-- ---------------------------------------------------------------------------
-- RPCs
-- ---------------------------------------------------------------------------

-- Create a club and return its id (the creator becomes owner via trigger).
create function public.create_club(p_name text, p_description text default null)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id uuid := gen_random_uuid();
begin
  -- No RETURNING: the creator can only SELECT the club once the owner row exists.
  insert into public.clubs (id, name, description, created_by)
  values (v_id, trim(p_name), nullif(trim(p_description), ''), auth.uid());
  return v_id;
end;
$$;

-- What someone holding an invite code sees before joining. Works signed out too,
-- so the join page can show the club name. Reveals nothing for invalid codes.
create function public.preview_club_invite(p_code text)
returns table (club_id uuid, club_name text, member_count bigint, role public.club_role)
language sql
stable
security definer
set search_path = ''
as $$
  select c.id, c.name,
    (select count(*) from public.club_memberships m where m.club_id = c.id),
    i.role
  from public.club_invites i
  join public.clubs c on c.id = i.club_id
  where i.code = upper(trim(p_code))
    and i.revoked_at is null
    and i.expires_at > now()
    and (i.max_uses is null or i.use_count < i.max_uses);
$$;

create function public.redeem_club_invite(p_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invite public.club_invites%rowtype;
  v_user uuid := auth.uid();
  v_inserted int;
begin
  if v_user is null then
    raise exception 'not signed in' using errcode = '28000';
  end if;

  select * into v_invite from public.club_invites
  where code = upper(trim(p_code))
  for update;

  if not found
     or v_invite.revoked_at is not null
     or v_invite.expires_at <= now()
     or (v_invite.max_uses is not null and v_invite.use_count >= v_invite.max_uses) then
    raise exception 'invite is invalid or expired' using errcode = 'P0002';
  end if;

  insert into public.club_memberships (club_id, user_id, role)
  values (v_invite.club_id, v_user, v_invite.role)
  on conflict (club_id, user_id) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted > 0 then
    update public.club_invites set use_count = use_count + 1 where id = v_invite.id;
  end if;

  return v_invite.club_id;
end;
$$;

-- Owners change anyone's role; admins can only promote/demote between member and admin
-- for people who aren't owners. Ownership moves with transfer_club_ownership.
create function public.set_club_member_role(p_club uuid, p_user uuid, p_role public.club_role)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_my_role public.club_role := app.club_role_of(p_club);
  v_their_role public.club_role := app.club_role_of(p_club, p_user);
begin
  if p_role = 'owner' then
    raise exception 'use transfer_club_ownership' using errcode = '22023';
  end if;
  if v_their_role is null then
    raise exception 'not a member' using errcode = 'P0002';
  end if;
  if v_their_role = 'owner' or v_my_role is null or v_my_role = 'member' then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  update public.club_memberships set role = p_role where club_id = p_club and user_id = p_user;
end;
$$;

create function public.transfer_club_ownership(p_club uuid, p_new_owner uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if app.club_role_of(p_club) is distinct from 'owner' then
    raise exception 'only the owner can transfer ownership' using errcode = '42501';
  end if;
  if app.club_role_of(p_club, p_new_owner) is null then
    raise exception 'new owner must be a member' using errcode = 'P0002';
  end if;
  update public.club_memberships set role = 'admin' where club_id = p_club and user_id = auth.uid();
  update public.club_memberships set role = 'owner' where club_id = p_club and user_id = p_new_owner;
end;
$$;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.clubs enable row level security;
alter table public.club_memberships enable row level security;
alter table public.club_invites enable row level security;

create policy clubs_select_member on public.clubs for select to authenticated
  using (app.is_club_member(id));
create policy clubs_insert on public.clubs for insert to authenticated
  with check (created_by = auth.uid());
create policy clubs_update_admin on public.clubs for update to authenticated
  using (app.is_club_admin(id)) with check (app.is_club_admin(id));
create policy clubs_delete_owner on public.clubs for delete to authenticated
  using (app.club_role_of(id) = 'owner');

create policy memberships_select on public.club_memberships for select to authenticated
  using (app.is_club_member(club_id));
-- No insert/update policies: joining goes through redeem_club_invite and role changes
-- through set_club_member_role / transfer_club_ownership.
-- Leave a club yourself (owners must transfer first), or remove someone below you.
create policy memberships_delete on public.club_memberships for delete to authenticated
  using (
    role <> 'owner'
    and (
      user_id = auth.uid()
      or app.club_role_of(club_id) = 'owner'
      or (app.club_role_of(club_id) = 'admin' and role = 'member')
    )
  );

create policy invites_select_admin on public.club_invites for select to authenticated
  using (app.is_club_admin(club_id));
-- Admins create member invites; only the owner may create invites that grant admin.
create policy invites_insert_admin on public.club_invites for insert to authenticated
  with check (
    created_by = auth.uid()
    and use_count = 0
    and revoked_at is null
    and (
      (role = 'member' and app.is_club_admin(club_id))
      or app.club_role_of(club_id) = 'owner'
    )
  );

revoke update on public.club_invites from authenticated;
grant update (revoked_at, expires_at, max_uses) on public.club_invites to authenticated;
create policy invites_update_admin on public.club_invites for update to authenticated
  using (app.is_club_admin(club_id)) with check (app.is_club_admin(club_id));

revoke execute on function public.create_club(text, text) from public, anon;
grant execute on function public.create_club(text, text) to authenticated;
revoke execute on function public.redeem_club_invite(text) from public, anon;
revoke execute on function public.set_club_member_role(uuid, uuid, public.club_role) from public, anon;
revoke execute on function public.transfer_club_ownership(uuid, uuid) from public, anon;
grant execute on function public.redeem_club_invite(text) to authenticated;
grant execute on function public.set_club_member_role(uuid, uuid, public.club_role) to authenticated;
grant execute on function public.transfer_club_ownership(uuid, uuid) to authenticated;
grant execute on function public.preview_club_invite(text) to anon, authenticated;
