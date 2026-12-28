-- A book vote people can follow: an admin can go back from voting to nominations, everyone sees
-- how many have voted, and whoever nominated a book hears when an admin takes it out.

-- ---------------------------------------------------------------------------
-- Back to nominations
-- ---------------------------------------------------------------------------

-- The books stay. The votes don't: they ranked a list that can now change. A repeat tap finds the
-- round already back and changes nothing.
create function public.reopen_nominations(p_round uuid)
returns public.round_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round public.book_rounds%rowtype;
begin
  select * into v_round from public.book_rounds where id = p_round for update;
  if not found or not app.is_club_admin(v_round.club_id) then
    raise exception 'only club admins can run a round' using errcode = '42501';
  end if;
  if v_round.status <> 'voting' then
    return v_round.status;
  end if;
  update public.book_rounds set status = 'nominating' where id = p_round;
  delete from public.round_ballots where round_id = p_round;
  return 'nominating';
end;
$$;
revoke execute on function public.reopen_nominations(uuid) from public, anon;
grant execute on function public.reopen_nominations(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- How many have voted: a number, never who or for what
-- ---------------------------------------------------------------------------

-- Leaving the club takes your vote out of a round that's still open, as deleting your account
-- does. Otherwise nobody left had voted, and a book could still win on that vote.
create function app.drop_open_ballots()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.round_ballots b
  using public.book_rounds r
  where r.id = b.round_id and r.club_id = old.club_id and r.status <> 'closed' and b.user_id = old.user_id;
  return null;
end;
$$;
create trigger club_memberships_drop_ballots after delete on public.club_memberships
  for each row execute function app.drop_open_ballots();

delete from public.round_ballots b
using public.book_rounds r
where r.id = b.round_id and r.status <> 'closed'
  and not exists (select 1 from public.club_memberships m where m.club_id = r.club_id and m.user_id = b.user_id);

create function public.round_votes_in(p_round uuid)
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::int
  from public.round_ballots b
  join public.book_rounds r on r.id = b.round_id
  where b.round_id = p_round and app.is_club_member(r.club_id);
$$;
revoke execute on function public.round_votes_in(uuid) from public, anon;
grant execute on function public.round_votes_in(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Telling people
-- ---------------------------------------------------------------------------

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'nomination_removed', 'poll', 'club_read', 'member_joined',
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
  'finish_behind',
  'message', 'club_message', 'message_reply',
  'loan_request', 'loan_lent', 'loan_asked_back', 'loan_due', 'loan_past_due', 'loan_more_time', 'loan_returned'
));

-- As before, plus going back to nominations. Only the round's latest step is worth an unread row.
create or replace function app.notify_rounds()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.status is not distinct from old.status then
    return null;
  end if;
  delete from public.notifications
  where subject_id = new.id and kind in ('round_nominating', 'round_voting') and read_at is null;
  if new.status = 'nominating' then
    perform app.notify_club_members(new.club_id, 'round_nominating', coalesce(auth.uid(), new.created_by), new.id,
      jsonb_build_object('round_title', new.title, 'nominations_per_member', new.nominations_per_member,
        'reopened', tg_op = 'UPDATE'));
  elsif tg_op = 'UPDATE' and old.status = 'nominating' and new.status = 'voting' then
    perform app.notify_club_members(new.club_id, 'round_voting', auth.uid(), new.id,
      jsonb_build_object('round_title', new.title));
  end if;
  return null;
end;
$$;

-- As before, plus the chat's line for going back to nominations.
create or replace function app.chat_club_events()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  case tg_table_name
    when 'meetings' then
      perform app.chat_event(new.club_id, coalesce(auth.uid(), new.created_by),
        jsonb_build_object('type', 'meeting', 'meeting_id', new.id, 'title', new.title, 'starts_at', new.starts_at, 'timezone', new.timezone));
    when 'book_rounds' then
      if new.status = 'nominating' and (tg_op = 'INSERT' or old.status = 'voting') then
        perform app.chat_event(new.club_id, coalesce(auth.uid(), new.created_by), jsonb_build_object('type', 'nominating', 'title', new.title));
      elsif tg_op = 'UPDATE' and old.status = 'nominating' and new.status = 'voting' then
        perform app.chat_event(new.club_id, coalesce(auth.uid(), new.created_by), jsonb_build_object('type', 'voting', 'title', new.title));
      end if;
    when 'polls' then
      perform app.chat_event(new.club_id, coalesce(auth.uid(), new.created_by), jsonb_build_object('type', 'poll', 'title', new.question));
    when 'club_books' then
      perform app.chat_event(new.club_id, coalesce(auth.uid(), new.added_by),
        jsonb_build_object('type', 'book', 'book_id', new.book_id, 'title', (select b.title from public.books b where b.id = new.book_id), 'status', new.status));
    when 'club_memberships' then
      if new.role <> 'owner' then
        perform app.chat_event(new.club_id, new.user_id, jsonb_build_object('type', 'joined'));
      end if;
  end case;
  return null;
end;
$$;

-- A nomination an admin took out. Not when its round was canceled (the round is gone by then),
-- when its nominator took it out or has left the club, or for the club's own books.
create function app.notify_nomination_removed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round public.book_rounds%rowtype;
begin
  if auth.uid() is null or old.nominated_by is null or old.nominated_by = auth.uid() or old.from_overlap then
    return null;
  end if;
  select * into v_round from public.book_rounds where id = old.round_id;
  if not found or v_round.status = 'closed' or not app.is_club_admin(v_round.club_id)
    or app.club_role_of(v_round.club_id, old.nominated_by) is null then
    return null;
  end if;
  perform app.notify(old.nominated_by, 'nomination_removed', auth.uid(), v_round.club_id, v_round.id,
    jsonb_build_object(
      'club_name', (select name from public.clubs where id = v_round.club_id),
      'round_title', v_round.title,
      'round_status', v_round.status,
      'book_title', (select title from public.books where id = old.book_id)));
  return null;
end;
$$;
create trigger round_nominations_notify after delete on public.round_nominations
  for each row execute function app.notify_nomination_removed();
