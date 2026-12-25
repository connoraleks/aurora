-- Two things that went out of date: a meeting's line in its club's chat, and the club goal
-- that disappeared the day it was reached.

-- ---------------------------------------------------------------------------
-- A meeting's line in the chat
-- ---------------------------------------------------------------------------
-- The line kept the name and time the meeting was made with (app.chat_club_events). It now
-- says what the meeting says, and that the meeting was canceled once it is gone.

/** A line of club news as it stands now. Only a meeting changes after its line is written. */
create function app.chat_event_now(p_event jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when p_event ->> 'type' = 'meeting' then coalesce(
    (
      select p_event || jsonb_build_object('title', m.title, 'starts_at', m.starts_at, 'timezone', m.timezone)
      from public.meetings m where m.id = (p_event ->> 'meeting_id')::uuid
    ),
    -- No time to turn up at, and no page to open.
    (p_event - array['meeting_id', 'starts_at', 'timezone']) || jsonb_build_object('canceled', true)
  ) else p_event end;
$$;
revoke execute on function app.chat_event_now(jsonb) from public, anon, authenticated;

-- As in 20270325000200, except for 'event'.
/** A message as the signed-in person may see it, with the one it replies to. Null when it isn't theirs to know about. */
create or replace function app.message_json(m public.messages, p_place numeric)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_state text := app.message_state(m, p_place);
  v_open boolean := v_state = 'open';
  r public.messages;
  v_reply text;
begin
  if v_state is null or v_state = 'blocked' then
    return null;
  end if;
  if m.reply_to is not null and v_state in ('open', 'covered') then
    select * into r from public.messages x where x.id = m.reply_to;
    v_reply := app.message_state(r, case when r.book_id is not null then app.chat_place(r.book_id) end);
  end if;
  return jsonb_build_object(
    'id', m.id,
    'kind', m.kind,
    'state', v_state,
    'created_at', m.created_at,
    'edited_at', case when v_open then m.edited_at end,
    'author', (
      select jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url)
      from public.profiles p where p.id = m.author_id
    ),
    'body', case when v_open then m.body end,
    -- So the app that sent it can swap its own "Sending" copy for this one.
    'client_id', case when m.author_id = auth.uid() then m.client_id end,
    'event', case when v_open then app.chat_event_now(m.event) end,
    -- An admin reading what they took down for everyone else.
    'hidden', m.hidden_at is not null,
    'book', case when m.book_id is not null and v_state in ('open', 'covered') then (
      select jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', public.cover_for(b.id, auth.uid()))
      from public.books b where b.id = m.book_id
    ) end,
    'percent', case when v_state in ('open', 'covered') then m.percent end,
    'covered_by_other', m.covered_by is not null and m.covered_by <> m.author_id,
    'can_reveal', v_state = 'covered' and p_place is null,
    'reply', case when v_reply in ('open', 'covered', 'deleted', 'hidden') then jsonb_build_object(
      'id', r.id,
      'state', v_reply,
      'author_name', (select p.display_name from public.profiles p where p.id = r.author_id),
      'body', case when v_reply = 'open' then app.comment_snippet(r.body) end
    ) end,
    'reactions', case when v_open then coalesce((
      select jsonb_agg(jsonb_build_object('kind', x.kind, 'count', x.n, 'mine', x.mine) order by x.first)
      from (
        select mr.kind, count(*) as n, bool_or(mr.user_id = auth.uid()) as mine, min(mr.created_at) as first
        from public.message_reactions mr where mr.message_id = m.id group by mr.kind
      ) x
    ), '[]'::jsonb) else '[]'::jsonb end
  );
end;
$$;

/** Whoever has the chat open sees the line change. */
create function app.meetings_signal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform app.chat_signal(c.id) from public.conversations c where c.club_id = old.club_id;
  return null;
end;
$$;
revoke execute on function app.meetings_signal() from public, anon, authenticated;
create trigger meetings_moved_signal after update on public.meetings
  for each row when (old.starts_at is distinct from new.starts_at or old.title is distinct from new.title)
  execute function app.meetings_signal();
create trigger meetings_canceled_signal after delete on public.meetings
  for each row execute function app.meetings_signal();

-- ---------------------------------------------------------------------------
-- The club goal's year
-- ---------------------------------------------------------------------------

-- The year a club's goal is about on `p_now`: this year, except in December when this year has
-- no goal and next year's is the one to plan. A goal that was reached stays up until the year
-- is over; the goal screens offer next year's under it (nextClubGoalYear in
-- src/domain/club-goals.ts).
create or replace function app.club_goal_year(p_club uuid, p_now timestamptz default now())
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when extract(month from p_now at time zone 'UTC') = 12 and not exists (
      select 1 from public.club_goals g
      where g.club_id = p_club and g.year = extract(year from p_now at time zone 'UTC')::int
    ) then extract(year from p_now at time zone 'UTC')::int + 1
    else extract(year from p_now at time zone 'UTC')::int
  end;
$$;
