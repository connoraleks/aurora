-- Marking a book finished always records when, whichever client does it.
--
-- The web app logs a 100% progress event, which sets finished_on. The iPhone app (and any
-- direct update) only changed `status`, leaving finished_on empty and progress where it
-- was, so the book never counted toward the yearly goal or "books this year".

create function app.user_books_finished()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'finished' and (tg_op = 'INSERT' or old.status is distinct from 'finished') then
    new.finished_on := coalesce(new.finished_on, current_date);
    new.progress_percent := 100;
  end if;
  return new;
end;
$$;

create trigger user_books_finished before insert or update of status on public.user_books
  for each row execute function app.user_books_finished();

-- Books already marked finished without a date: use the last time the row changed.
update public.user_books
set finished_on = (updated_at at time zone 'utc')::date, progress_percent = 100
where status = 'finished' and finished_on is null;
