-- Undo for two answers that used to be final the moment they were tapped.
--
-- * Declining a club invite: the club can't ask again for 7 days, so a slip cost a week.
-- * "Not now" to a friend who asked for a book: they can't ask again for 2 weeks.
--
-- Both apps show a note with Undo for a few seconds after either. These two put the invite or
-- the request back as it was, for whoever answered it, within ten minutes of the answer (the
-- note is short, the margin is for a slow connection). The other person hears nothing either
-- way: neither answer is told to them.

/** Takes back a decline: the invite waits for the caller's answer again. */
create function public.undo_decline_club_invite(p_invite uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.club_member_invites i
  set status = 'pending', responded_at = null
  where i.id = p_invite and i.invitee_id = auth.uid()
    and i.status = 'declined' and i.responded_at > now() - interval '10 minutes'
    and (i.inviter_id is null or not app.is_blocked_pair(auth.uid(), i.inviter_id))
    -- They may have joined through a link since.
    and not exists (select 1 from public.club_memberships m where m.club_id = i.club_id and m.user_id = auth.uid());
  if not found then
    raise exception 'this invite is no longer open' using errcode = 'P0002';
  end if;
end;
$$;

/** Takes back "Not now": the friend is where they were in line, by when they asked. */
create function public.undo_loan_not_now(p_loan uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- The copy first, as answer_loan_request does.
  perform 1 from public.user_books ub join public.book_loans l on l.user_book_id = ub.id
  where l.id = p_loan and l.owner_id = auth.uid() for update of ub;
  update public.book_loans l
  set status = 'asked', answered_at = null
  where l.id = p_loan and l.owner_id = auth.uid()
    and l.status = 'declined' and l.answered_at > now() - interval '10 minutes'
    -- Still on the lending shelf, and still friends: what a new request needs too.
    and exists (select 1 from public.lendable_books b where b.user_book_id = l.user_book_id)
    and app.are_friends(l.borrower_id, l.owner_id);
  if not found then
    raise exception 'loan_no_request' using errcode = 'P0001', hint = 'That request is no longer open.';
  end if;
end;
$$;

revoke execute on function public.undo_decline_club_invite(uuid) from public, anon;
grant execute on function public.undo_decline_club_invite(uuid) to authenticated;
revoke execute on function public.undo_loan_not_now(uuid) from public, anon;
grant execute on function public.undo_loan_not_now(uuid) to authenticated;
