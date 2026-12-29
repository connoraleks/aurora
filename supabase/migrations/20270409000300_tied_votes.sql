-- A tied vote goes to the book everyone likes (Connor, 2026-12-29): points count as before, and
-- between books with as many points, the one whose lowest ranking is better comes first. Only then
-- the one with more 1st places, and then the one nominated first. A book somebody left off their
-- ballot is last on it.
--
-- A round that has closed keeps the winner it ended with on top, also where the old rule picked it.
-- `lowest_place` is new (0 when nobody voted), so both apps can say what decided a tie.
drop function public.round_results(uuid);

create function public.round_results(p_round uuid)
returns table (nomination_id uuid, book_id uuid, points bigint, first_place bigint, ballots bigint, lowest_place bigint)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_club uuid := app.round_club(p_round);
begin
  if v_club is null or not app.is_club_member(v_club) then
    return;
  end if;
  -- Totals stay secret until the round closes, so early results can't sway votes.
  if app.round_status_of(p_round) <> 'closed' then
    return;
  end if;
  return query
    with n as (
      select id, book_id, created_at, count(*) over () as total
      from public.round_nominations where round_id = p_round
    ),
    b as (
      select ranking from public.round_ballots where round_id = p_round
    ),
    placed as (
      select n.id as nom, n.total, array_position(b.ranking, n.id) as pos
      from n cross join b
    ),
    scored as (
      select nom,
        coalesce(sum(total - pos + 1), 0)::bigint as points,
        count(*) filter (where pos = 1) as firsts,
        max(coalesce(pos, total))::bigint as lowest
      from placed group by nom
    )
    select n.id, n.book_id, coalesce(s.points, 0), coalesce(s.firsts, 0), (select count(*) from b), coalesce(s.lowest, 0)
    from n
    left join scored s on s.nom = n.id
    order by
      coalesce(s.points, 0) desc,
      n.book_id is not distinct from (select r.winner_book_id from public.book_rounds r where r.id = p_round) desc,
      s.lowest,
      s.firsts desc,
      n.created_at;
end;
$$;

revoke execute on function public.round_results(uuid) from public, anon;
grant execute on function public.round_results(uuid) to authenticated;
