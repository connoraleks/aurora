-- "Reading now" from progress logs, not only from the iPhone reader.
--
-- Until now only the in-app reader lit up the green ring (its heartbeat calls set_reading_now).
-- Someone listening on Audible who logs from a player screenshot (Share > Book Worms), taps +
-- on the Home Screen widget, or logs from the log sheet showed nothing live. Now a fresh log
-- marks them as reading that book for a while (PRESENCE_LOG_FRESH_SECONDS in
-- src/domain/social.ts, mirrored in ios/Aurora/Services/SocialAPI.swift); apps show it as
-- "logged 4m ago" rather than "for 12 min", since a log says when, not how long.
--
-- Done here, in the database, so every way of logging is covered (the widget and the share
-- extension save straight to the REST API) and older app builds get it too.

alter table public.reading_presence
  add column via text not null default 'reader',
  add constraint reading_presence_via check (via in ('reader', 'log'));

comment on column public.reading_presence.via is
  'reader: the in-app reader''s heartbeat (updated_at = last beat). log: a progress log (updated_at = when it was logged).';

-- The reader's heartbeat takes over from a log presence (same rules as before otherwise).
create or replace function public.set_reading_now(p_book uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_book is null or not app.shows_reading_now(auth.uid()) then
    delete from public.reading_presence where user_id = auth.uid();
    return;
  end if;
  insert into public.reading_presence (user_id, book_id, via)
  values (auth.uid(), p_book, 'reader')
  on conflict (user_id) do update
    set book_id = excluded.book_id,
        -- A new book, a gap of 10+ minutes, or coming from a log starts a new sitting.
        started_at = case
          when public.reading_presence.book_id <> excluded.book_id
            or public.reading_presence.updated_at < now() - interval '10 minutes'
            or public.reading_presence.via <> 'reader'
          then now()
          else public.reading_presence.started_at
        end,
        updated_at = now(),
        via = 'reader';
  -- The heartbeat comes every couple of minutes; a minute's precision is plenty.
  update public.user_books
  set last_active_at = now()
  where user_id = auth.uid() and book_id = p_book
    and (last_active_at is null or last_active_at < now() - interval '1 minute');
end;
$$;

-- A fresh log (made in the last 15 minutes) lights up "reading now" for that book. Skipped:
-- the in-app reader's own progress syncs (its heartbeat already covers them), imports, old
-- logs that reach the server late (a widget log can wait in the App Group for hours), and
-- anyone who turned "Show when I'm reading" off. A finish ends it: they're done with the book.
create function app.progress_events_presence()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_at timestamptz := least(new.created_at, now());
begin
  if new.source <> 'manual' or new.created_at < now() - interval '15 minutes' then
    return null;
  end if;
  if not app.shows_reading_now(new.user_id) then
    return null;
  end if;
  if new.percent >= 100 then
    delete from public.reading_presence
    where user_id = new.user_id and book_id = new.book_id and via = 'log';
    return null;
  end if;
  insert into public.reading_presence as p (user_id, book_id, started_at, updated_at, via)
  values (new.user_id, new.book_id, v_at, v_at, 'log')
  on conflict (user_id) do update
    set book_id = excluded.book_id,
        started_at = case
          when p.via = 'log' and p.book_id = excluded.book_id and p.updated_at >= excluded.updated_at - interval '15 minutes'
          then p.started_at
          else excluded.started_at
        end,
        updated_at = excluded.updated_at,
        via = 'log'
    -- Leave an open reader alone, and never let an older log move presence back in time.
    where not (p.via = 'reader' and p.updated_at > now() - interval '5 minutes')
      and p.updated_at <= excluded.updated_at;
  return null;
end;
$$;

create trigger progress_events_presence after insert on public.progress_events
  for each row execute function app.progress_events_presence();

-- Undo on a log (the widget's Undo, or deleting it) takes back the presence it made.
create function app.progress_events_unpresence()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.reading_presence
  where user_id = old.user_id and book_id = old.book_id and via = 'log'
    and updated_at <= old.created_at;
  return null;
end;
$$;

create trigger progress_events_unpresence after delete on public.progress_events
  for each row execute function app.progress_events_unpresence();
