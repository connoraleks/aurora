-- Taking back a finish, or any other move between shelves.
--
-- Finishing a book by mistake used to cost the reader their place: moving it back to Reading now
-- left it at 100%, so every comment and spoiler in their clubs stayed open. Two changes:
--
-- 1. A book that leaves Read gets a place below the end again, whichever app moves it.
-- 2. Undo: shelf_undo_point() before a move, undo_shelf_move() to take the move back whole
--    (place, dates, stack, spot on the shelf, "Finish by" plan and the reading log).

-- 1. Leaving Read -----------------------------------------------------------------------------

-- Within a week, a finish that is taken back is a slip: its log entry goes (or, if it holds a
-- note or minutes, stays at the place before it), and the reader is where they were. After that
-- it's a book read again, which starts at the beginning.
create function app.user_books_left_read()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_finish public.progress_events%rowtype;
  v_place numeric := 0;
begin
  select * into v_finish from public.progress_events
  where user_book_id = new.id
  order by created_at desc, id desc limit 1;

  if v_finish.percent < 100 then
    v_place := v_finish.percent;
  elsif v_finish.created_at > now() - interval '7 days' then
    select e.percent into v_place from public.progress_events e
    where e.user_book_id = new.id and e.id <> v_finish.id
    order by e.created_at desc, e.id desc limit 1;
    -- Straight after another finish: this one was a second read, from the start.
    if v_place is null or v_place >= 100 then
      v_place := 0;
    end if;

    if v_finish.note is null and v_finish.minutes is null then
      delete from public.progress_events where id = v_finish.id;
    else
      update public.progress_events set percent = v_place, page = null, position_seconds = null, chapter_label = null
      where id = v_finish.id;
    end if;
    update public.user_books set finished_on = null where id = new.id;
  end if;

  -- The status again too: deleting an entry can put a book back in Read (progress_events_unapply).
  update public.user_books set status = new.status, progress_percent = v_place
  where id = new.id and (status, progress_percent) is distinct from (new.status, v_place);
  return null;
end;
$$;

create trigger user_books_left_read after update of status on public.user_books
  for each row when (old.status = 'finished' and new.status <> 'finished' and new.progress_percent >= 100)
  execute function app.user_books_left_read();

-- 2. Undo -------------------------------------------------------------------------------------

/**
 * How one of the reader's books stands right now. The apps ask for it before a move, keep it
 * while Undo shows, and hand it back to undo_shelf_move as it is. Null for anyone else's book.
 */
create function public.shelf_undo_point(p_user_book uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'status', ub.status,
    'progress_percent', ub.progress_percent,
    'started_on', ub.started_on,
    'finished_on', ub.finished_on,
    'last_active_at', ub.last_active_at,
    'stack_id', ub.stack_id,
    'stack_position', ub.stack_position,
    'read_position', ub.read_position,
    -- Reading now is renumbered around the book you were last in, so keep its place in the row.
    'library_position', case when ub.status = 'reading' then (
      select o.rn from (
        select r.id, row_number() over (order by r.library_position, r.updated_at desc) as rn
        from public.user_books r where r.user_id = ub.user_id and r.status = 'reading'
      ) o where o.id = ub.id
    ) else ub.library_position end,
    'finish_by', (select g.finish_by from public.finish_goals g where g.user_book_id = ub.id),
    'remind', (select g.remind from public.finish_goals g where g.user_book_id = ub.id),
    'finishes', (select coalesce(jsonb_agg(e.id), '[]') from public.progress_events e where e.user_book_id = ub.id and e.percent >= 100),
    -- Moving a book out of Read can drop the entry that finished it.
    'finish', (
      select to_jsonb(e) from public.progress_events e
      where e.user_book_id = ub.id and e.percent >= 100
      order by e.created_at desc, e.id desc limit 1
    )
  )
  from public.user_books ub
  where ub.id = p_user_book and ub.user_id = (select auth.uid());
$$;

/** Puts one of the reader's own books back to a shelf_undo_point. */
create function public.undo_shelf_move(p_user_book uuid, p_point jsonb)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_was public.user_books%rowtype := jsonb_populate_record(null::public.user_books, p_point);
  v_finish public.progress_events%rowtype := jsonb_populate_record(null::public.progress_events, nullif(p_point -> 'finish', 'null'));
  v_left public.shelf_status;
begin
  select status into v_left from public.user_books where id = p_user_book and user_id = (select auth.uid());
  if v_left is null or v_was.status is null then
    raise exception 'not your shelf entry' using errcode = '42501';
  end if;

  -- The reading log first: its triggers move the book too, and the lines below have the last word.
  -- A finish that goes leaves its note and minutes behind, at the place the book goes back to.
  with gone as (
    delete from public.progress_events
    where user_book_id = p_user_book and percent >= 100
      and not (p_point -> 'finishes') @> to_jsonb(id)
    returning *
  )
  insert into public.progress_events (user_book_id, format, percent, source, note, minutes, created_at)
  select user_book_id, format, v_was.progress_percent, source, note, minutes, created_at
  from gone where note is not null or minutes is not null;
  if v_finish.id is not null and not exists (
    select 1 from public.progress_events where id = v_finish.id and percent >= 100
  ) then
    delete from public.progress_events where id = v_finish.id and user_book_id = p_user_book;
    insert into public.progress_events (user_book_id, format, percent, page, position_seconds, chapter_label, source, note, minutes, created_at)
    values (p_user_book, v_finish.format, 100, v_finish.page, v_finish.position_seconds, v_finish.chapter_label, v_finish.source, v_finish.note, v_finish.minutes, v_finish.created_at);
  end if;

  update public.user_books set status = v_was.status where id = p_user_book and status <> v_was.status;
  update public.user_books
  set progress_percent = v_was.progress_percent,
      started_on = v_was.started_on,
      finished_on = v_was.finished_on,
      last_active_at = v_was.last_active_at,
      library_position = v_was.library_position,
      read_position = v_was.read_position,
      -- A stack that emptied when the book left is gone, and stays gone.
      stack_id = (select s.id from public.book_stacks s where s.id = v_was.stack_id and s.user_id = (select auth.uid()))
  where id = p_user_book;
  update public.user_books set stack_position = v_was.stack_position
  where id = p_user_book and stack_id is not null;

  -- Coming back to Reading now put the book first; the ones it passed move up again.
  if v_was.status = 'reading' and v_left <> 'reading' then
    update public.user_books set library_position = library_position - 1
    where user_id = (select auth.uid()) and status = 'reading' and id <> p_user_book
      and library_position between 2 and v_was.library_position;
  end if;

  if p_point ->> 'finish_by' is not null then
    insert into public.finish_goals (user_book_id, finish_by, remind)
    values (p_user_book, (p_point ->> 'finish_by')::date, coalesce((p_point ->> 'remind')::boolean, true))
    on conflict (user_book_id) do nothing;
  end if;
end;
$$;

revoke execute on function app.user_books_left_read() from public, anon, authenticated;
revoke execute on function public.shelf_undo_point(uuid) from public, anon;
revoke execute on function public.undo_shelf_move(uuid, jsonb) from public, anon;
grant execute on function public.shelf_undo_point(uuid) to authenticated;
grant execute on function public.undo_shelf_move(uuid, jsonb) to authenticated;
