-- A book the admin ticks when starting a round, wanted on one list only, is the admin's own
-- nomination: it counts as one of theirs and carries their name. Before, every ticked book was
-- "From our wishlists" and didn't count, so an admin who had just put a book in read "0/2 used".
-- Books on two or more lists are still the club's: they carry no name's nomination, and the note
-- says how many lists they're on. Ticked past the number each member gets, a book goes in the
-- same way, so nobody is ever over it.
create or replace function public.start_round(
  p_club uuid,
  p_title text default null,
  p_per_member integer default 2,
  p_books uuid[] default '{}'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round uuid;
  v_each integer := coalesce(p_per_member, 2);
begin
  if not app.is_club_admin(p_club) then
    raise exception 'only club admins can do that' using errcode = '42501';
  end if;
  if cardinality(p_books) > 50 then
    raise exception 'too many books' using errcode = '22023';
  end if;

  insert into public.book_rounds (club_id, title, nominations_per_member, created_by)
  values (
    p_club,
    coalesce(nullif(btrim(p_title), ''), to_char(now() + interval '12 days', 'FMMonth') || ' pick'),
    v_each,
    auth.uid()
  )
  returning id into v_round;

  -- The club's: what more than one of them wants, then what was ticked past the admin's own.
  perform set_config('app.overlap_seed', 'on', true);
  insert into public.round_nominations (round_id, book_id, pitch)
  select v_round, t.book_id, 'On ' || t.wanted_count || case when t.wanted_count = 1 then ' wishlist' else ' wishlists' end
  from (
    select w.book_id, w.wanted_count, row_number() over (partition by w.wanted_count >= 2 order by w.ordinality) as nth
    from public.club_vote_books(p_club, 50) with ordinality w
    where w.book_id = any (p_books)
  ) t
  where t.wanted_count >= 2 or t.nth > v_each;
  perform set_config('app.overlap_seed', 'off', true);

  -- The admin's own. What just went in is nominated, so it isn't in the list any more.
  insert into public.round_nominations (round_id, book_id)
  select v_round, w.book_id
  from public.club_vote_books(p_club, 50) w
  where w.book_id = any (p_books);

  return v_round;
end;
$$;

-- The rounds taking nominations now, the same way: only start_round wrote that note, and only on
-- a book from one list.
with put_in as (
  select n.id,
    row_number() over (partition by n.round_id, n.nominated_by order by n.created_at, n.id)
      + (select count(*) from public.round_nominations o
         where o.round_id = n.round_id and o.nominated_by = n.nominated_by and not o.from_overlap)
      <= r.nominations_per_member as own
  from public.round_nominations n
  join public.book_rounds r on r.id = n.round_id
  where r.status = 'nominating' and n.from_overlap and n.pitch = 'From our wishlists'
)
update public.round_nominations n
set from_overlap = not p.own, pitch = case when p.own then null else 'On 1 wishlist' end
from put_in p
where p.id = n.id;
