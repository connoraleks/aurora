-- A round ended by accident: "Open voting" turned into "Close and pick the winner" under the same
-- finger, and a repeat tap closed the vote two seconds after it opened. With no votes, the book
-- nominated first "won" and went into Up next.
--
-- Now the app says which step it's moving on from (`p_from`), so a repeat of the first tap does
-- nothing. And voting between several books can't close until someone has voted: with no votes
-- there is no winner. One book on its own can still be closed on: that's an admin choosing it.
-- An app from before this sends no `p_from`, and still gets the second rule.
drop function public.advance_round(uuid);
create function public.advance_round(p_round uuid, p_from public.round_status default null)
returns public.round_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round public.book_rounds%rowtype;
  v_winner uuid;
begin
  select * into v_round from public.book_rounds where id = p_round for update;
  if not found or not app.is_club_admin(v_round.club_id) then
    raise exception 'only club admins can run a round' using errcode = '42501';
  end if;
  -- Already moved on: the round is where the caller wanted it.
  if v_round.status is distinct from coalesce(p_from, v_round.status) then
    return v_round.status;
  end if;

  if v_round.status = 'nominating' then
    if not exists (select 1 from public.round_nominations where round_id = p_round) then
      raise exception 'nominate at least one book first' using errcode = '22023';
    end if;
    update public.book_rounds set status = 'voting' where id = p_round;
    return 'voting';
  elsif v_round.status = 'voting' then
    if not exists (select 1 from public.round_ballots where round_id = p_round)
      and (select count(*) from public.round_nominations where round_id = p_round) > 1 then
      raise exception 'nobody has voted yet' using errcode = '22023';
    end if;
    update public.book_rounds set status = 'closed', closed_at = now() where id = p_round;
    select r.book_id into v_winner from public.round_results(p_round) r limit 1;
    update public.book_rounds set winner_book_id = v_winner where id = p_round;
    if v_winner is not null then
      insert into public.club_books (club_id, book_id, status, added_by)
      values (
        v_round.club_id, v_winner,
        case when exists (select 1 from public.club_books where club_id = v_round.club_id and status = 'current')
          then 'upcoming'::public.club_book_status else 'current'::public.club_book_status end,
        auth.uid()
      )
      on conflict (club_id, book_id) do nothing;
    end if;
    return 'closed';
  end if;
  return v_round.status;
end;
$$;
revoke execute on function public.advance_round(uuid, public.round_status) from public, anon;
grant execute on function public.advance_round(uuid, public.round_status) to authenticated;
