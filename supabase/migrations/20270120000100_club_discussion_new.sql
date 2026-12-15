-- "N new" on a club page's Discussion buttons, counted the same way as the club card's
-- "N new comments" (club_cards.new_comments): comments you can read that you haven't seen,
-- posted since your last visit to that book's discussion or unlocked by your reading since
-- then. Before this the club page counted unread notifications, which are cleared by opening
-- the club and only exist when a notification was made, so the two numbers disagreed.
-- One row per club book in the club that has something new; nothing for non-members.
create function public.club_discussion_new(p_club uuid)
returns table (club_book_id uuid, new_comments int)
language sql
stable
set search_path = ''
as $$
  select cb.id, count(c.id)::int
  from public.club_memberships m
  join public.club_books cb on cb.club_id = m.club_id
  left join public.discussion_visits v on v.user_id = m.user_id and v.club_book_id = cb.id
  join public.comments c
    on c.club_book_id = cb.id
   and c.author_id is distinct from m.user_id
   and c.deleted_at is null
   and c.hidden_at is null
   and (c.created_at > coalesce(v.seen_at, m.joined_at) or c.anchor_percent > coalesce(v.seen_percent, 100))
  where m.club_id = p_club and m.user_id = auth.uid()
  group by cb.id
$$;

revoke execute on function public.club_discussion_new(uuid) from public, anon;
grant execute on function public.club_discussion_new(uuid) to authenticated;
