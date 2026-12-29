-- From the vote's winner to the club's next book.
--
-- A winner waits in Up next while the club reads something else, and an admin starts it. Starting
-- a book from there told nobody: the note and the chat's line came only when a book was added.
-- And a winner the club had already finished once stayed in its finished books, with no way to it.

-- ---------------------------------------------------------------------------
-- Starting a book, in one step
-- ---------------------------------------------------------------------------

-- The book being read ends and this one starts, with the day the club aims to finish it by. Both
-- or neither: in two steps, losing the connection between them left the club with no book. One
-- that's already the club's book is left alone, so a repeat tap doesn't tell everyone twice.
-- Phones that haven't updated still take the two steps.
create function public.start_club_book(p_club_book uuid, p_finish_by date default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_club uuid;
begin
  select club_id into v_club from public.club_books where id = p_club_book;
  if v_club is null or not app.is_club_admin(v_club) then
    raise exception 'only club admins can start a book' using errcode = '42501';
  end if;
  -- One at a time, so two admins starting two books don't leave the club with both.
  perform 1 from public.clubs where id = v_club for update;
  if exists (select 1 from public.club_books where id = p_club_book and status = 'current') then
    return;
  end if;
  update public.club_books set status = 'finished' where club_id = v_club and status = 'current';
  update public.club_books set status = 'current', finish_by = p_finish_by where id = p_club_book;
end;
$$;
revoke execute on function public.start_club_book(uuid, date) from public, anon;
grant execute on function public.start_club_book(uuid, date) to authenticated;

-- ---------------------------------------------------------------------------
-- Everyone hears when it starts
-- ---------------------------------------------------------------------------

-- As before, plus a book that starts from Up next, with its day, and a finished one that wins
-- again. An unread note about the same book ("won the vote") gives way to the new one.
create or replace function app.notify_club_books()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    delete from public.notifications where subject_id = new.id and kind = 'club_read' and read_at is null;
  end if;
  perform app.notify_club_members(new.club_id, 'club_read', coalesce(auth.uid(), new.added_by), new.id,
    jsonb_build_object(
      'book_title', (select title from public.books where id = new.book_id),
      'book_id', new.book_id,
      'club_book_id', new.id,
      'status', new.status,
      'finish_by', new.finish_by,
      -- Picked by a vote that just closed? Starting the winner right after is news of its own.
      'from_vote', (tg_op = 'INSERT' or old.status = 'finished') and exists (
        select 1 from public.book_rounds r
        where r.club_id = new.club_id and r.winner_book_id = new.book_id and r.closed_at > now() - interval '1 minute'
      )
    ));
  return null;
end;
$$;

create trigger club_books_started_notify after update of status on public.club_books
  for each row when (old.status is distinct from new.status and (new.status = 'current' or old.status = 'finished'))
  execute function app.notify_club_books();

create trigger club_books_started_chat after update of status on public.club_books
  for each row when (old.status is distinct from new.status and (new.status = 'current' or old.status = 'finished'))
  execute function app.chat_club_events();

-- ---------------------------------------------------------------------------
-- A winner the club has read before
-- ---------------------------------------------------------------------------

-- As before, but a finished book that wins comes back to Up next, or is started when the club
-- reads nothing, with its discussion. One already in Up next stays there.
create or replace function public.advance_round(p_round uuid, p_from public.round_status default null)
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
      insert into public.club_books as cb (club_id, book_id, status, added_by)
      values (
        v_round.club_id, v_winner,
        case when exists (select 1 from public.club_books where club_id = v_round.club_id and status = 'current')
          then 'upcoming'::public.club_book_status else 'current'::public.club_book_status end,
        auth.uid()
      )
      on conflict (club_id, book_id) do update set status = excluded.status, finish_by = null where cb.status = 'finished';
    end if;
    return 'closed';
  end if;
  return v_round.status;
end;
$$;
