-- The finish-by reminder told a reader "You're a little behind" in a book they had not
-- started: a date set on a Want to read book counts as behind from the second day. The
-- reminder still helps there, so it now says whether the book has been started ("started"
-- in the notification), and both apps say "Time to start" when it hasn't.
-- Also: the pace no longer leans on the order the planner checks things in to avoid
-- dividing by zero for a plan whose day has passed.

create or replace function public.queue_finish_reminders()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_goal record;
  v_count int := 0;
begin
  for v_goal in
    select g.user_book_id, g.user_id, g.finish_by, ub.book_id, b.title,
      ub.progress_percent > 0 as started,
      (100 - ub.progress_percent) / 100 as share_left,
      greatest(1, g.finish_by - current_date + 1) as days_left,
      case when ub.format = 'audiobook' then ub.total_seconds end as seconds,
      case when ub.format is distinct from 'audiobook' then coalesce(ub.total_pages, b.page_count) end as pages
    from public.finish_goals g
    join public.user_books ub on ub.id = g.user_book_id
    join public.books b on b.id = ub.book_id
    where g.remind and g.finish_by >= current_date and ub.status in ('reading', 'want_to_read')
      and (g.reminded_at is null or g.reminded_at < now() - interval '70 hours')
      -- The straight line from where they started, less one day's reading of grace.
      and ub.progress_percent < g.from_percent
        + (100 - g.from_percent) * (current_date - g.set_on - 1)::numeric / nullif(g.finish_by - g.set_on + 1, 0)
    for update of g skip locked
  loop
    update public.finish_goals set reminded_at = now() where user_book_id = v_goal.user_book_id;
    perform app.notify(
      v_goal.user_id, 'finish_behind', null, null, v_goal.user_book_id,
      jsonb_build_object(
        'book_id', v_goal.book_id, 'book_title', v_goal.title, 'finish_by', v_goal.finish_by,
        'started', v_goal.started,
        'per_day', case
          when v_goal.pages is not null then greatest(1, ceil(greatest(1, round(v_goal.share_left * v_goal.pages)) / v_goal.days_left))
          when v_goal.seconds is not null then greatest(1, ceil(v_goal.share_left * v_goal.seconds / 60 / v_goal.days_left))
          else greatest(1, ceil(v_goal.share_left * 100 / v_goal.days_left))
        end,
        'per_day_unit', case when v_goal.pages is not null then 'pages' when v_goal.seconds is not null then 'minutes' else 'percent' end
      ),
      'finish_behind:' || v_goal.user_book_id::text
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
