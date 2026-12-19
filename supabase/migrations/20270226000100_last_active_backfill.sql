-- Fill "last active" from what people did before user_last_active existed.
--
-- 20270224000100_last_active started recording activity at deploy time, so
-- anyone who hadn't opened the app or done anything since then had no row,
-- and Friends fell back to their last progress log (a friend who cheered
-- this afternoon but last logged yesterday read "1d ago"). This seeds each
-- person's row from the latest thing they did in the tables the live
-- triggers watch. It only ever moves a time forward, so running it again,
-- or after new activity, changes nothing.

insert into public.user_last_active (user_id, active_at)
select a.user_id, max(a.at)
from (
  select user_id, created_at as at from public.progress_events
  union all select from_user, created_at from public.cheers
  union all select author_id, created_at from public.comments
  union all select user_id, created_at from public.comment_reactions
  union all select user_id, greatest(created_at, updated_at) from public.quotes
  union all select author_id, created_at from public.friend_notes
  union all select author_id, created_at from public.guestbook_entries
  union all select user_id, created_at from public.poll_votes
  union all select user_id, updated_at from public.meeting_rsvps
  union all select user_id, updated_at from public.reading_presence
) a
join public.profiles p on p.id = a.user_id
where a.at is not null and a.at <= now()
group by a.user_id
on conflict (user_id) do update
  set active_at = excluded.active_at
  where public.user_last_active.active_at < excluded.active_at;
