-- Tell people when a club becomes theirs.
--
-- Handing a club over (transfer_club_ownership) and inheriting one from an owner who deleted
-- their account (delete_my_account) both changed the owner without a word to them. Each now
-- writes a `club_owner` notification, in the "Club news" settings group (what
-- app.notification_category answers for a kind it doesn't list). Only for changes from here
-- on: nothing is written for clubs that changed hands before this.

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report',
  'club_invite',
  'club_owner',
  'duel_challenge', 'duel_accepted', 'duel_result',
  'club_quest',
  'club_goal',
  'feedback',
  'guestbook',
  'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached',
  'buddy_invite', 'buddy_joined', 'buddy_week',
  'finish_behind'
));

-- As before, plus the notification, and the old owner's own one goes if they never read it
-- (they'd be told they own a club they have already handed on).
create or replace function public.transfer_club_ownership(p_club uuid, p_new_owner uuid)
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

  delete from public.notifications
  where user_id = auth.uid() and club_id = p_club and kind = 'club_owner' and read_at is null;
  perform app.notify(p_new_owner, 'club_owner', auth.uid(), p_club, p_club,
    jsonb_build_object('club_name', (select name from public.clubs where id = p_club)));
end;
$$;

-- As before, plus the notification. It names nobody: the account behind the name is gone.
create or replace function public.delete_my_account()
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
      perform app.notify(heir, 'club_owner', null, owned.club_id, owned.club_id,
        jsonb_build_object('club_name', (select name from public.clubs where id = owned.club_id)));
    end if;
  end loop;

  perform set_config('app.deleting_account', me::text, true);
  delete from auth.users where id = me;
end;
$$;
