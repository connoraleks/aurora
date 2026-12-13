-- The Library's Reading now section follows the same rule as Home's main book: when you're
-- active in a Reading book (open it in the reader, log progress, start it, or drag it to the
-- front; see last_active_at in 20270110000300_main_book.sql), it moves to the front of the
-- section. The rest keep the order they had, so you can still arrange them by hand.

-- Renumbers a reader's Reading section 1, 2, 3… with p_entry first and the others in the order
-- the Library showed them (placed by place, unplaced first, newest update first).
create function app.reading_to_front(p_user uuid, p_entry uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.user_books ub
  set library_position = o.rn
  from (
    select id, row_number() over (order by id = p_entry desc, library_position, updated_at desc) as rn
    from public.user_books
    where user_id = p_user and status = 'reading'
  ) o
  where ub.id = o.id and ub.library_position is distinct from o.rn;
$$;

revoke execute on function app.reading_to_front(uuid, uuid) from public;

-- After a Reading book becomes the one you were last in. The renumbering only changes
-- library_position, so it doesn't fire this again (and keeps updated_at, see
-- user_books_library_order).
create function app.user_books_reading_to_front()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'reading' and new.last_active_at is not null
     and (tg_op = 'INSERT' or old.last_active_at is null or new.last_active_at > old.last_active_at) then
    perform app.reading_to_front(new.user_id, new.id);
  end if;
  return null;
end;
$$;

-- Any update, not "of last_active_at": starting a book stamps it in a before trigger.
create trigger user_books_reading_to_front after insert or update on public.user_books
  for each row execute function app.user_books_reading_to_front();

-- Once now: every Reading section in last-active order, so the Library matches Home today.
update public.user_books ub
set library_position = o.rn
from (
  select id, row_number() over (
    partition by user_id
    order by last_active_at desc nulls last, updated_at desc
  ) as rn
  from public.user_books
  where status = 'reading'
) o
where ub.id = o.id;
