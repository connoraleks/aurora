-- Books read before they were shelved.
--
-- Shelving a book you read years ago as "finished" used to stamp it with today's date, so it
-- counted toward this year's goal and "books this year". (Time read and streaks are fixed in
-- the stats code: a book whose first entry is the finish counts no reading time.)
--
-- finish_book_earlier() marks a shelf entry finished on a past date, or with no date at all
-- when the reader doesn't remember. Without a date the book still counts as read, just not
-- toward any year. No progress event is logged, so nothing is credited to today.

create function public.finish_book_earlier(p_user_book uuid, p_finished_on date default null)
returns void
language plpgsql
set search_path = ''
as $$
begin
  -- A day of slack for readers ahead of UTC.
  if p_finished_on > current_date + 1 then
    raise exception 'finish date is in the future' using errcode = '22023';
  end if;

  -- RLS limits this to the caller's own shelf. Changing status fires user_books_finished,
  -- which fills in today's date; the second update sets the real one (or clears it).
  update public.user_books
  set status = 'finished',
      progress_percent = 100,
      started_on = case when started_on > p_finished_on then null else started_on end
  where id = p_user_book;
  if not found then
    raise exception 'not your shelf entry' using errcode = '42501';
  end if;

  update public.user_books set finished_on = p_finished_on where id = p_user_book;
end;
$$;

revoke execute on function public.finish_book_earlier(uuid, date) from public, anon;
grant execute on function public.finish_book_earlier(uuid, date) to authenticated;

-- Existing data: finished books nobody logged their way through (no progress at all, or a
-- first entry that is already the finish) were shelved as past reads and got the day they
-- were added as their finish date. Clear it so they stop counting toward this year; readers
-- can set the real date on the book page.
update public.user_books ub
set finished_on = null
where ub.status = 'finished'
  and ub.finished_on is not null
  and coalesce(
    (select e.percent from public.progress_events e where e.user_book_id = ub.id order by e.created_at, e.id limit 1),
    100
  ) >= 100;
