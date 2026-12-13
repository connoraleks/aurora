-- Invite people to a club from inside the app.
--
-- Until now the only way in was an invite link (club_invites + redeem_club_invite). Admins can
-- now pick a friend, or find someone by name, and send them an invite they accept or decline
-- in the app. The invite shows up under Clubs and as a notification (push and email follow the
-- "Friends" settings group, which now covers club invites too). Links stay for people who
-- aren't on Book Worms yet.
--
-- Safety and privacy:
-- * Only club admins invite, the same people who can make invite links.
-- * Nobody across a block can be invited, or sees an invite from the other.
-- * Friends can always invite you. Anyone else needs your "Who can send you friend requests"
--   setting to let them (everyone, or clubmates), so that setting is the single
--   "who can reach me" switch.
-- * A declined invite can't be sent again to the same club for 7 days, and an admin can send
--   at most 40 invites a day, so invites can't be used to pester people.

create table public.club_member_invites (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  invitee_id uuid not null references public.profiles (id) on delete cascade,
  inviter_id uuid references public.profiles (id) on delete set null,
  status text not null default 'pending',
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  constraint club_member_invites_status check (status in ('pending', 'accepted', 'declined', 'cancelled')),
  constraint club_member_invites_not_self check (invitee_id <> inviter_id)
);

-- One row per person per club: inviting again reuses it.
create unique index club_member_invites_pair on public.club_member_invites (club_id, invitee_id);
create index club_member_invites_invitee_idx on public.club_member_invites (invitee_id) where status = 'pending';
create index club_member_invites_inviter_idx on public.club_member_invites (inviter_id, created_at);

alter table public.club_member_invites enable row level security;

-- You see invites sent to you (unless a block came between you), and club admins see their club's.
-- Writes only go through the functions below.
create policy club_member_invites_select on public.club_member_invites for select to authenticated
  using (
    (invitee_id = auth.uid() and (inviter_id is null or not app.is_blocked_pair(auth.uid(), inviter_id)))
    or app.is_club_admin(club_id)
  );

grant select on public.club_member_invites to authenticated;
grant all on public.club_member_invites to service_role;

-- ---------------------------------------------------------------------------
-- Who may invite whom
-- ---------------------------------------------------------------------------

/**
 * Why p_from can't invite p_to into p_club right now, or null if they can.
 * 'member' (already in), 'invited' (already waiting), 'declined' (said no in the last 7 days),
 * 'unavailable' (blocked, privacy, or not set up yet). 'unavailable' never says which.
 */
create function app.club_invite_block_reason(p_club uuid, p_from uuid, p_to uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when exists (select 1 from public.club_memberships where club_id = p_club and user_id = p_to) then 'member'
    when exists (
      select 1 from public.club_member_invites
      where club_id = p_club and invitee_id = p_to and status = 'pending'
    ) then 'invited'
    when p_to = p_from
      or app.is_blocked_pair(p_from, p_to)
      or not exists (select 1 from public.profiles where id = p_to and onboarded_at is not null)
      or not (app.are_friends(p_from, p_to) or app.accepts_friend_request(p_from, p_to))
      then 'unavailable'
    when exists (
      select 1 from public.club_member_invites
      where club_id = p_club and invitee_id = p_to and status = 'declined'
        and responded_at > now() - interval '7 days'
    ) then 'declined'
    else null
  end;
$$;

-- ---------------------------------------------------------------------------
-- Sending, answering and cancelling
-- ---------------------------------------------------------------------------

/** An admin invites someone. Returns the invite's id. */
create function public.invite_to_club(p_club uuid, p_user uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_reason text;
  v_id uuid;
begin
  if v_me is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if not app.is_club_admin(p_club) then
    raise exception 'only club admins can invite people' using errcode = '42501';
  end if;
  if (
    select count(*) from public.club_member_invites
    where inviter_id = v_me and created_at > now() - interval '1 day'
  ) >= 40 then
    raise exception 'too many invites today, try again tomorrow' using errcode = 'P0001';
  end if;

  v_reason := app.club_invite_block_reason(p_club, v_me, p_user);
  if v_reason = 'member' then
    raise exception 'already in this club' using errcode = 'P0001';
  elsif v_reason = 'invited' then
    raise exception 'already invited' using errcode = 'P0001';
  elsif v_reason = 'declined' then
    raise exception 'they declined recently' using errcode = 'P0001';
  elsif v_reason is not null then
    raise exception 'you can''t invite this person' using errcode = '42501';
  end if;

  insert into public.club_member_invites as i (club_id, invitee_id, inviter_id)
  values (p_club, p_user, v_me)
  on conflict (club_id, invitee_id) do update
    set inviter_id = excluded.inviter_id, status = 'pending', created_at = now(), responded_at = null
  returning i.id into v_id;
  return v_id;
end;
$$;

/** The invitee accepts (joins as a member) or declines. Returns the club's id. */
create function public.respond_to_club_invite(p_invite uuid, p_accept boolean)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invite public.club_member_invites%rowtype;
begin
  select * into v_invite from public.club_member_invites
  where id = p_invite and invitee_id = auth.uid()
  for update;
  if not found or v_invite.status <> 'pending'
     or (v_invite.inviter_id is not null and app.is_blocked_pair(auth.uid(), v_invite.inviter_id)) then
    raise exception 'this invite is no longer open' using errcode = 'P0002';
  end if;

  update public.club_member_invites
  set status = case when p_accept then 'accepted' else 'declined' end, responded_at = now()
  where id = p_invite;

  if p_accept then
    insert into public.club_memberships (club_id, user_id, role)
    values (v_invite.club_id, auth.uid(), 'member')
    on conflict (club_id, user_id) do nothing;
    -- Counts toward the inviter's Recruiter stamp, like joining through their link.
    if v_invite.inviter_id is not null then
      insert into app.club_invite_joins (invite_id, club_id, inviter_id, user_id)
      values (null, v_invite.club_id, v_invite.inviter_id, auth.uid())
      on conflict do nothing;
    end if;
  end if;
  return v_invite.club_id;
end;
$$;

/** A club admin withdraws an invite that hasn't been answered. */
create function public.cancel_club_invite(p_invite uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.club_member_invites
  set status = 'cancelled', responded_at = now()
  where id = p_invite and status = 'pending' and app.is_club_admin(club_id);
  if not found then
    raise exception 'this invite is no longer open' using errcode = 'P0002';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reading invites
-- ---------------------------------------------------------------------------

/**
 * Invites waiting for you, with enough about the club to decide: you can't see a club's
 * page until you're in it.
 */
create function public.my_club_invites()
returns table (
  id uuid,
  club_id uuid,
  club_name text,
  club_description text,
  member_count int,
  current_book_title text,
  current_book_cover text,
  inviter_id uuid,
  inviter_name text,
  inviter_username text,
  inviter_avatar text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    i.id, c.id, c.name, c.description,
    (select count(*)::int from public.club_memberships m where m.club_id = c.id),
    cb.title, cb.cover_url,
    p.id, p.display_name, p.username, p.avatar_url,
    i.created_at
  from public.club_member_invites i
  join public.clubs c on c.id = i.club_id
  left join public.profiles p on p.id = i.inviter_id
  left join lateral (
    select b.title, coalesce(cb.cover_url, b.cover_url) as cover_url
    from public.club_books cb
    join public.books b on b.id = cb.book_id
    where cb.club_id = c.id and cb.status = 'current'
    order by cb.created_at desc
    limit 1
  ) cb on true
  where auth.uid() is not null
    and i.invitee_id = auth.uid()
    and i.status = 'pending'
    and (i.inviter_id is null or not app.is_blocked_pair(auth.uid(), i.inviter_id))
  order by i.created_at desc;
$$;

/**
 * The "Invite people" picker: with no query, your friends; with one, people matching it by
 * username or name (friends first). Each row says whether you can invite them, and if not, why
 * ('member', 'invited', 'declined', 'unavailable'). People who can't be invited only appear
 * when they're your friends, so search never reveals anyone's privacy settings.
 */
create function public.club_invite_options(p_club uuid, p_query text default null, p_limit int default 30)
returns table (
  id uuid,
  username text,
  display_name text,
  avatar_url text,
  is_friend boolean,
  state text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_q text := lower(regexp_replace(coalesce(p_query, ''), '[^a-zA-Z0-9_ ]', '', 'g'));
begin
  if v_me is null or not app.is_club_admin(p_club) then
    return;
  end if;
  v_q := left(trim(v_q), 40);

  return query
  select o.id, o.username, o.display_name, o.avatar_url, o.is_friend, o.state
  from (
    select
      p.id, p.username, p.display_name, p.avatar_url,
      app.are_friends(v_me, p.id) as is_friend,
      coalesce(app.club_invite_block_reason(p_club, v_me, p.id), 'can_invite') as state
    from public.profiles p
    where p.id <> v_me
      and p.onboarded_at is not null
      and not app.is_blocked_pair(v_me, p.id)
      and (
        (v_q = '' and app.are_friends(v_me, p.id))
        or (
          char_length(v_q) >= 2
          and (p.username like replace(v_q, ' ', '_') || '%' or lower(p.display_name) like '%' || v_q || '%')
        )
      )
  ) o
  where o.is_friend or o.state <> 'unavailable'
  order by o.is_friend desc, (o.state = 'can_invite') desc, lower(o.display_name)
  limit least(greatest(coalesce(p_limit, 30), 1), 100);
end;
$$;

/** Pending invites an admin has sent for their club, for the "Invited" list and cancelling. */
create function public.club_pending_invites(p_club uuid)
returns table (
  id uuid,
  invitee_id uuid,
  username text,
  display_name text,
  avatar_url text,
  inviter_name text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select i.id, p.id, p.username, p.display_name, p.avatar_url, ip.display_name, i.created_at
  from public.club_member_invites i
  join public.profiles p on p.id = i.invitee_id
  left join public.profiles ip on ip.id = i.inviter_id
  where i.club_id = p_club and i.status = 'pending'
    and app.is_club_admin(p_club)
    and not app.is_blocked_pair(auth.uid(), p.id)
  order by i.created_at desc;
$$;

revoke execute on function public.invite_to_club(uuid, uuid) from public, anon;
grant execute on function public.invite_to_club(uuid, uuid) to authenticated;
revoke execute on function public.respond_to_club_invite(uuid, boolean) from public, anon;
grant execute on function public.respond_to_club_invite(uuid, boolean) to authenticated;
revoke execute on function public.cancel_club_invite(uuid) from public, anon;
grant execute on function public.cancel_club_invite(uuid) to authenticated;
revoke execute on function public.my_club_invites() from public, anon;
grant execute on function public.my_club_invites() to authenticated;
revoke execute on function public.club_invite_options(uuid, text, int) from public, anon;
grant execute on function public.club_invite_options(uuid, text, int) to authenticated;
revoke execute on function public.club_pending_invites(uuid) from public, anon;
grant execute on function public.club_pending_invites(uuid) to authenticated;
revoke execute on function app.club_invite_block_reason(uuid, uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Recruiter: joins through a direct invite count too (they have no link to point at)
-- ---------------------------------------------------------------------------

alter table app.club_invite_joins drop constraint club_invite_joins_pkey;
alter table app.club_invite_joins alter column invite_id drop not null;
create unique index club_invite_joins_once on app.club_invite_joins (club_id, user_id, inviter_id);

-- ---------------------------------------------------------------------------
-- Blocking someone withdraws invites between you
-- ---------------------------------------------------------------------------

create function app.blocks_cancel_club_invites()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.club_member_invites
  set status = 'cancelled', responded_at = now()
  where status = 'pending'
    and ((inviter_id = new.blocker_id and invitee_id = new.blocked_id)
      or (inviter_id = new.blocked_id and invitee_id = new.blocker_id));
  return new;
end;
$$;

create trigger blocks_cancel_club_invites after insert on public.blocks
  for each row execute function app.blocks_cancel_club_invites();

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report',
  'club_invite'
));

-- Club invites follow the "Friends" settings group (push and email on by default).
create or replace function app.notification_category(p_kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind = 'reply' then 'replies'
    when p_kind = 'discussion' then 'discussion'
    when p_kind like 'meeting_%' then 'meetings'
    when p_kind in ('friend_request', 'friend_accepted', 'club_invite') then 'friends'
    when p_kind = 'cheer' then 'cheers'
    else 'clubs'
  end;
$$;

create function app.notify_club_member_invites()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'pending' and (tg_op = 'INSERT' or old.status <> 'pending' or old.created_at <> new.created_at) then
    -- A fresh invite replaces any older notification about this one.
    delete from public.notifications where subject_id = new.id and kind = 'club_invite';
    perform app.notify(
      new.invitee_id, 'club_invite', new.inviter_id, new.club_id, new.id,
      jsonb_build_object(
        'club_name', (select name from public.clubs where id = new.club_id),
        'username', (select username from public.profiles where id = new.inviter_id)
      )
    );
  elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status <> 'pending' then
    if new.status = 'cancelled' then
      -- Withdrawn: it disappears from their list, like a cancelled friend request.
      delete from public.notifications where subject_id = new.id and kind = 'club_invite';
    else
      update public.notifications set read_at = coalesce(read_at, now())
      where subject_id = new.id and kind = 'club_invite';
    end if;
  end if;
  return null;
end;
$$;

create trigger club_member_invites_notify after insert or update on public.club_member_invites
  for each row execute function app.notify_club_member_invites();

-- Joining through a link also settles any invite you had to that club.
create function app.memberships_settle_invites()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.club_member_invites
  set status = 'accepted', responded_at = now()
  where club_id = new.club_id and invitee_id = new.user_id and status = 'pending';
  return null;
end;
$$;

create trigger club_memberships_settle_invites after insert on public.club_memberships
  for each row execute function app.memberships_settle_invites();
