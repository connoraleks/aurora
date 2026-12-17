-- Club superlatives (thread "Build profile showcases and favorites", personalization idea 16).
-- A club can hand out a few friendly titles for the last 90 days: who talked most in the
-- discussions, who came to the most meetings, who finished the most of the club's books, who
-- read the most pages, whose nominations won. Off until the owner or an admin switches it
-- on (clubs.superlatives), like the name and the look (clubs_update_admin).
--
-- Kind by design:
-- * Only firsts. There is no ranking, no runner-up and no title for doing least.
-- * A title needs a real lead: a minimum amount, and at most two members tied for it. With
--   three or more level, nobody holds it. Clubs of fewer than three members hand out none
--   (with two, every title would point at the other one).
-- * Nothing new is revealed. Comments, RSVPs and nominations are already the club's to see.
--   The two reading titles only count the members quests count (app.quest_members: reading
--   shared with the club, and nobody in a block with another member), and are shown only to
--   people allowed to see the holder's reading. A title whose holder is in a block with the
--   viewer is left out for that viewer.
--
-- Counted on read (a handful of indexed counts for one club); nothing is stored.

alter table public.clubs add column superlatives boolean not null default false;

comment on column public.clubs.superlatives is 'Club superlatives are on: members see the club''s titles for the last 90 days. Set by the owner or an admin.';

-- The club's titles as the viewer may see them, or null for someone who isn't a member:
--   { "enabled": bool, "can_edit": bool, "members": int, "since": "YYYY-MM-DD",
--     "titles": [ { "key", "amount", "holders": [user ids] } ] }
-- Keys, in order: talker (comments), regular (meetings said "going" to, once held),
-- finisher (club books finished), page_turner (pages read), tastemaker (winning nominations).
create function public.club_superlatives(p_club uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_enabled boolean;
  v_from timestamptz := now() - interval '90 days';
  v_members uuid[];
  v_readers uuid[];
  v_titles jsonb;
begin
  if v_user is null or not app.is_club_member(p_club) then
    return null;
  end if;
  select c.superlatives into v_enabled from public.clubs c where c.id = p_club;
  v_members := coalesce((select array_agg(m.user_id) from public.club_memberships m where m.club_id = p_club), '{}');

  if not coalesce(v_enabled, false) or cardinality(v_members) < 3 then
    return jsonb_build_object(
      'enabled', coalesce(v_enabled, false),
      'can_edit', app.is_club_admin(p_club),
      'members', cardinality(v_members),
      'since', to_char(v_from at time zone 'UTC', 'YYYY-MM-DD'),
      'titles', '[]'::jsonb
    );
  end if;

  v_readers := coalesce((select array_agg(m) from app.quest_members(p_club) m), '{}');

  with counts (key, ord, least_amount, reading, user_id, amount) as (
    select 'talker', 1, 3, false, c.author_id, count(*)::int
    from public.comments c
    where c.club_id = p_club and c.author_id = any (v_members)
      and c.created_at >= v_from and c.deleted_at is null and c.hidden_at is null
    group by c.author_id
    union all
    select 'regular', 2, 2, false, r.user_id, count(*)::int
    from public.meeting_rsvps r
    join public.meetings m on m.id = r.meeting_id
    where m.club_id = p_club and m.starts_at >= v_from and m.starts_at < now()
      and r.response = 'going' and r.user_id = any (v_members)
    group by r.user_id
    union all
    select 'finisher', 3, 2, true, ub.user_id, count(*)::int
    from public.user_books ub
    join public.club_books cb on cb.book_id = ub.book_id and cb.club_id = p_club
    where ub.user_id = any (v_readers) and ub.status = 'finished'
      and ub.finished_on >= (v_from at time zone 'UTC')::date
    group by ub.user_id
    union all
    select 'page_turner', 4, 100, true, p.user_id, round(sum(p.pages))::int
    from app.competition_pages(v_readers, v_from, now(), 'UTC') p
    group by p.user_id
    union all
    select 'tastemaker', 5, 1, false, n.nominated_by, count(*)::int
    from public.book_rounds br
    join public.round_nominations n on n.round_id = br.id and n.book_id = br.winner_book_id
    where br.club_id = p_club and br.status = 'closed' and br.closed_at >= v_from
      and n.nominated_by = any (v_members)
    group by n.nominated_by
  ),
  firsts as (
    select c.key, c.ord, c.least_amount, c.reading, c.user_id, c.amount,
      max(c.amount) over (partition by c.key) as top
    from counts c
  ),
  titles as (
    select f.key, f.ord, f.reading, f.top as amount, array_agg(f.user_id order by f.user_id) as holders
    from firsts f
    where f.amount = f.top and f.top >= f.least_amount
    group by f.key, f.ord, f.reading, f.top
  )
  select coalesce(jsonb_agg(
    jsonb_build_object('key', t.key, 'amount', t.amount, 'holders', to_jsonb(t.holders))
    order by t.ord
  ), '[]'::jsonb)
  into v_titles
  from titles t
  where cardinality(t.holders) <= 2
    and not exists (
      select 1 from unnest(t.holders) h
      where app.is_blocked_pair(v_user, h) or (t.reading and not app.can_see_reader(h))
    );

  return jsonb_build_object(
    'enabled', true,
    'can_edit', app.is_club_admin(p_club),
    'members', cardinality(v_members),
    'since', to_char(v_from at time zone 'UTC', 'YYYY-MM-DD'),
    'titles', v_titles
  );
end;
$$;

revoke execute on function public.club_superlatives(uuid) from public, anon;
grant execute on function public.club_superlatives(uuid) to authenticated;
