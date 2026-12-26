-- Next book vote, while no round is open: show what the club wants to read, and let an admin
-- start the round with the books they tick. Before, members got one line and admins an empty form.

-- What the club could vote on next: the most wanted first, then each member's newest wish in
-- turn, so one long list doesn't take every place. The same answer as the wishlist page
-- (app.club_wishes decides who may see what), with your own wishes in it and without the club's
-- own books and the ones already nominated.
create function public.club_vote_books(p_club uuid, p_limit integer default 8)
returns table (
  match_key text, book_id uuid, title text, authors text[], cover_url text, wanted_by uuid[],
  wanted_count integer, in_club boolean, nominated boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select w.match_key, b.id, b.title, b.authors, b.cover_url, w.wanted_by, w.wanted_count, w.in_club, w.nominated
  from app.club_wishes(p_club, true) w
  join public.books b on b.id = w.book_id
  where not w.in_club and not w.nominated
  order by w.wanted_count desc,
    row_number() over (partition by w.wanted_by order by w.added_at desc nulls last, b.title),
    w.added_at desc nulls last, b.title
  limit greatest(1, least(coalesce(p_limit, 8), 50));
$$;

revoke execute on function public.club_vote_books(uuid, integer) from public, anon;
grant execute on function public.club_vote_books(uuid, integer) to authenticated;

-- Starts a round, with books from the wishlists in it or with none. Those books don't use up the
-- admin's own nominations (app.overlap_seed, as in nominate_wishlist_overlaps). Only books the
-- admin is shown can go in this way, and the note on each says how many want it, never who.
-- No name given: "January pick", by the month the club will be reading it in.
create function public.start_round(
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
    coalesce(p_per_member, 2),
    auth.uid()
  )
  returning id into v_round;

  perform set_config('app.overlap_seed', 'on', true);
  insert into public.round_nominations (round_id, book_id, pitch)
  select v_round, w.book_id,
    case when w.wanted_count >= 2 then 'On ' || w.wanted_count || ' wishlists' else 'From our wishlists' end
  from public.club_vote_books(p_club, 50) w
  where w.book_id = any (p_books);
  perform set_config('app.overlap_seed', 'off', true);

  return v_round;
end;
$$;

revoke execute on function public.start_round(uuid, text, integer, uuid[]) from public, anon;
grant execute on function public.start_round(uuid, text, integer, uuid[]) to authenticated;
