-- Friend suggestions for the Friends search: people you most likely already know.
--
-- Three reasons, strongest first, and each person appears once under their strongest:
--   * 'invited_you' / 'joined_from_you': one of you joined a club through the other's invite.
--   * 'club': you share a club (the name of one shared club comes back for the label).
--   * 'mutual': a friend of a friend, with how many friends you have in common.
--
-- Never suggested: yourself, anyone you already have a friendship or request with (either
-- way), anyone across a block, anyone who hasn't finished signing up (same rule as people
-- search), and anyone whose "who can send me friend requests" setting wouldn't take a
-- request from you. Nobody is suggested by reading taste, and nothing outside the app is read.
--
-- friendships are only readable by their two people, so friends of friends go through this
-- security definer function, which returns a count and never says who the friends are.

create function public.friend_suggestions(p_limit int default 8)
returns table (
  id uuid,
  username text,
  display_name text,
  avatar_url text,
  reason text,
  club_name text,
  mutual_friends int
)
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select auth.uid() as id
  ),
  -- Everyone I have a friendship row with, accepted or pending, in either direction.
  linked as (
    select case when f.requester_id = me.id then f.addressee_id else f.requester_id end as id, f.status
    from public.friendships f
    join me on me.id in (f.requester_id, f.addressee_id)
  ),
  invited as (
    select x.id, min(x.reason) as reason
    from (
      select j.inviter_id as id, 'invited_you' as reason
      from app.club_invite_joins j
      join me on j.user_id = me.id
      where j.inviter_id is not null
      union all
      select j.user_id, 'joined_from_you'
      from app.club_invite_joins j
      join me on j.inviter_id = me.id
    ) x
    group by x.id
  ),
  clubmates as (
    select m2.user_id as id, min(c.name) as club_name
    from me
    join public.club_memberships m1 on m1.user_id = me.id
    join public.club_memberships m2 on m2.club_id = m1.club_id and m2.user_id <> me.id
    join public.clubs c on c.id = m1.club_id
    group by m2.user_id
  ),
  mutual as (
    select case when f.requester_id = l.id then f.addressee_id else f.requester_id end as id, count(*)::int as n
    from linked l
    join public.friendships f on f.status = 'accepted' and l.id in (f.requester_id, f.addressee_id)
    where l.status = 'accepted'
    group by 1
  ),
  candidates as (
    select i.id from invited i
    union
    select c.id from clubmates c
    union
    select m.id from mutual m
  )
  select
    p.id, p.username, p.display_name, p.avatar_url,
    case when i.id is not null then i.reason when c.id is not null then 'club' else 'mutual' end as reason,
    c.club_name,
    coalesce(m.n, 0) as mutual_friends
  from candidates x
  cross join me
  join public.profiles p on p.id = x.id
  left join invited i on i.id = p.id
  left join clubmates c on c.id = p.id
  left join mutual m on m.id = p.id
  where me.id is not null
    and p.id <> me.id
    and p.onboarded_at is not null
    and not exists (select 1 from linked l where l.id = p.id)
    and not app.is_blocked_pair(me.id, p.id)
    and app.accepts_friend_request(me.id, p.id)
  order by (i.id is not null) desc, (c.id is not null) desc, coalesce(m.n, 0) desc, lower(p.display_name), p.id
  limit least(greatest(coalesce(p_limit, 8), 1), 20);
$$;

revoke execute on function public.friend_suggestions(int) from public, anon;
grant execute on function public.friend_suggestions(int) to authenticated;
