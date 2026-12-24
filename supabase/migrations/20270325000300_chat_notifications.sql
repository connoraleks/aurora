-- Messages, part two: telling people (push, badges, a live signal) and reporting.
--
--   * One unread row per person and conversation, so a badge says how many conversations wait.
--     A friend's message pushes every time; a club's only the first one until you open it, and
--     again when someone answers you. Muted conversations write nothing.
--   * These rows are for push and badges only. The bell's list never shows them: the Messages
--     list does that job.
--   * Words only travel in a push when the message isn't tied to a book, and are taken back out
--     if it is covered, edited, deleted or hidden before the push goes.
--   * The live signal says "something new" and nothing else. The app then asks for the
--     messages, so the rules in 20270325000200 decide what it gets.

-- ---------------------------------------------------------------------------
-- Notification rows
-- ---------------------------------------------------------------------------

create function app.is_message_kind(p_kind text)
returns boolean
language sql
immutable
set search_path = ''
as $$ select p_kind in ('message', 'club_message', 'message_reply') $$;
grant execute on function app.is_message_kind(text) to authenticated;

/** Whether an iPhone app of this version ("1.3", "1.3.0 (24)") has messages. */
create function app.app_has_messages(p_version text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce((string_to_array(substring(p_version from '^\d{1,6}\.\d{1,6}'), '.'))::int[] >= '{1,3}'::int[], false);
$$;

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report',
  'club_invite',
  'club_owner',
  'duel_challenge', 'duel_accepted', 'duel_result',
  'club_quest',
  'club_goal',
  'feedback',
  'guestbook',
  'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached',
  'buddy_invite', 'buddy_joined', 'buddy_week',
  'finish_behind',
  'message', 'club_message', 'message_reply'
));

create or replace function app.notification_category(p_kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind = 'reply' then 'replies'
    when p_kind = 'discussion' then 'discussion'
    when p_kind like 'meeting_%' then 'meetings'
    when p_kind in ('friend_request', 'friend_accepted', 'club_invite', 'guestbook',
                    'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached')
      or p_kind like 'duel_%' or p_kind like 'buddy_%' then 'friends'
    when p_kind = 'cheer' then 'cheers'
    when app.is_message_kind(p_kind) then 'messages'
    else 'clubs'
  end;
$$;

alter policy notifications_select_own on public.notifications
  using (user_id = (select auth.uid()) and not app.is_message_kind(kind));

create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_left int;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  update public.notifications set read_at = now()
  where user_id = auth.uid() and read_at is null and not app.is_message_kind(kind) and (p_ids is null or id = any (p_ids));
  select count(*) into v_left from public.notifications where user_id = auth.uid() and read_at is null and not app.is_message_kind(kind);
  return v_left;
end;
$$;

create or replace function public.mark_notifications_read_for(p_club uuid default null, p_club_book uuid default null, p_friends boolean default false)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_left int;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  update public.notifications set read_at = now()
  where user_id = auth.uid() and read_at is null and not app.is_message_kind(kind)
    and (
      (p_club_book is not null and data ->> 'club_book_id' = p_club_book::text and kind in ('reply', 'discussion'))
      or (p_club is not null and p_club_book is null and club_id = p_club and kind not in ('reply', 'discussion'))
      or (p_friends and kind in ('friend_request', 'friend_accepted', 'duel_challenge', 'duel_accepted', 'duel_result'))
    );
  select count(*) into v_left from public.notifications where user_id = auth.uid() and read_at is null and not app.is_message_kind(kind);
  return v_left;
end;
$$;

/** Open counts. `messages` is how many conversations have something new (not muted). */
create or replace function public.notification_badges()
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform app.touch_last_active();
  return (
    select jsonb_build_object(
      'unread', count(*) filter (where not app.is_message_kind(kind)),
      'messages', count(*) filter (where app.is_message_kind(kind)),
      'friends', count(*) filter (where kind in ('friend_request', 'friend_accepted', 'duel_challenge', 'duel_accepted', 'duel_result')),
      'clubs', coalesce(
        (
          select jsonb_object_agg(club_id, n)
          from (
            select club_id, count(*) as n from public.notifications
            where user_id = auth.uid() and read_at is null and club_id is not null and not app.is_message_kind(kind)
            group by club_id
          ) per_club
        ),
        '{}'::jsonb
      )
    )
    from public.notifications
    where user_id = auth.uid() and read_at is null
  );
end;
$$;

/** As before; message pushes go only to apps that can show them. */
create or replace function public.claim_notification_deliveries(p_limit int default 200)
returns table (
  notification jsonb,
  email text,
  settings jsonb,
  filter_profanity boolean,
  unread int,
  devices jsonb,
  retry jsonb
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.notifications o set delivered_at = now()
  where o.delivered_at is null and o.created_at < now() - interval '2 days';

  return query
  with claimed as (
    update public.notifications n set delivered_at = now()
    where n.id in (
      select w.id from public.notifications w
      where w.delivered_at is null
        and not exists (
          select 1 from app.notification_retries r
          where r.notification_id = w.id and r.retry_at > now()
        )
      order by w.created_at
      limit greatest(1, least(p_limit, 500))
      for update of w skip locked
    )
    returning n.*
  )
  select
    to_jsonb(c.*),
    u.email::text,
    jsonb_build_object('notify', coalesce(s.notify, '{}'::jsonb), 'time_zone', s.time_zone),
    coalesce(p.filter_profanity, true),
    (select count(*)::int from public.notifications x where x.user_id = c.user_id and x.read_at is null),
    coalesce(
      (select jsonb_agg(jsonb_build_object('token', d.token, 'environment', d.environment))
       from public.push_devices d
       where d.user_id = c.user_id
         -- Apps from before messages existed have nowhere to open one.
         and (not app.is_message_kind(c.kind) or app.app_has_messages(d.app_version))),
      '[]'::jsonb
    ),
    (select jsonb_build_object('attempts', r.attempts, 'email', r.email, 'push', to_jsonb(r.push_tokens))
     from app.notification_retries r where r.notification_id = c.id)
  from claimed c
  join auth.users u on u.id = c.user_id
  left join public.profiles p on p.id = c.user_id
  left join public.user_settings s on s.user_id = c.user_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- A new message: who hears about it
-- ---------------------------------------------------------------------------

/** Everyone who can read a conversation right now. */
create function app.conversation_people(p_conversation uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id from public.conversations c
  join public.clubs k on k.id = c.club_id and k.chat_on
  join public.club_memberships m on m.club_id = c.club_id
  where c.id = p_conversation
  union all
  select p.id from public.conversations c
  cross join lateral (values (c.friend_a), (c.friend_b)) p (id)
  where c.id = p_conversation and c.kind = 'friends' and not app.is_blocked_pair(c.friend_a, c.friend_b);
$$;

create function app.messages_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.conversations;
  v_group text := 'chat:' || new.conversation_id;
  v_answered uuid;
  v_data jsonb;
begin
  select * into c from public.conversations where id = new.conversation_id;
  v_data := jsonb_build_object(
    'actor_name', app.display_name_of(new.author_id),
    'message_id', new.id,
    'club_name', (select k.name from public.clubs k where k.id = c.club_id),
    'snippet', case when new.book_id is null then app.comment_snippet(new.body) end
  );
  select r.author_id into v_answered from public.messages r where r.id = new.reply_to and r.author_id <> new.author_id;

  -- These push every time: the row starts over, so delivery is woken again.
  delete from public.notifications n
  where n.group_key = v_group and n.read_at is null
    and (c.kind = 'friends' or n.user_id = v_answered) and n.user_id <> new.author_id
    and n.user_id in (select app.conversation_people(c.id));

  insert into public.notifications (user_id, kind, actor_id, club_id, subject_id, group_key, data)
  select p.id,
    case when c.kind = 'friends' then 'message' when p.id = v_answered then 'message_reply' else 'club_message' end,
    new.author_id, c.club_id, c.id, v_group, v_data
  from app.conversation_people(c.id) p (id)
  left join public.conversation_state s on s.conversation_id = c.id and s.user_id = p.id
  where p.id <> new.author_id and not coalesce(s.muted, false)
    and not app.is_blocked_pair(p.id, new.author_id)
  on conflict (user_id, group_key) where read_at is null and group_key is not null do nothing;
  return null;
exception when others then
  -- Telling people is best effort; the message itself is already in.
  raise warning 'message notification failed: %', sqlerrm;
  return null;
end;
$$;
create trigger messages_notify after insert on public.messages
  for each row when (new.kind = 'text') execute function app.messages_notify();

/** Words leave the notification the moment they change or shouldn't be read. */
create function app.messages_unsay()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.deleted_at is not null or new.hidden_at is not null then
    delete from public.notifications where subject_id = new.conversation_id and data ->> 'message_id' = new.id::text and read_at is null;
  else
    update public.notifications set data = data - 'snippet'
    where subject_id = new.conversation_id and data ->> 'message_id' = new.id::text and data ? 'snippet';
  end if;
  return null;
end;
$$;
create trigger messages_unsay after update of body, book_id, deleted_at, hidden_at on public.messages
  for each row when (new.kind = 'text') execute function app.messages_unsay();

/** Nothing keeps waiting in a conversation somebody can't open any more. */
create function app.chat_forget_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  case tg_table_name
    when 'blocks' then
      delete from public.notifications n using public.conversations c
      where c.kind = 'friends' and c.friend_a = least(new.blocker_id, new.blocked_id) and c.friend_b = greatest(new.blocker_id, new.blocked_id)
        and n.subject_id = c.id and app.is_message_kind(n.kind);
    when 'club_memberships' then
      delete from public.notifications n where n.club_id = old.club_id and n.user_id = old.user_id and app.is_message_kind(n.kind);
    when 'clubs' then
      delete from public.notifications n where n.club_id = new.id and app.is_message_kind(n.kind);
    when 'conversations' then
      delete from public.notifications n where n.subject_id = old.id and app.is_message_kind(n.kind);
  end case;
  return null;
end;
$$;
create trigger blocks_chat after insert on public.blocks for each row execute function app.chat_forget_notifications();
create trigger club_memberships_chat_left after delete on public.club_memberships for each row execute function app.chat_forget_notifications();
create trigger clubs_chat_off after update of chat_on on public.clubs
  for each row when (old.chat_on and not new.chat_on) execute function app.chat_forget_notifications();
create trigger conversations_chat_gone after delete on public.conversations for each row execute function app.chat_forget_notifications();

/** Opening a conversation reads it, and its notification with it. */
create or replace function public.read_conversation(p_conversation uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not app.can_read_conversation(p_conversation) then
    return;
  end if;
  insert into public.conversation_state (conversation_id, user_id, last_read_at)
  values (p_conversation, auth.uid(), clock_timestamp())
  on conflict (conversation_id, user_id) do update set last_read_at = excluded.last_read_at;
  -- Its words were only there for the push.
  update public.notifications set read_at = now(), data = data - 'snippet'
  where user_id = auth.uid() and group_key = 'chat:' || p_conversation and read_at is null;
end;
$$;

create or replace function public.mute_conversation(p_conversation uuid, p_muted boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not app.can_read_conversation(p_conversation) then
    raise exception 'not your conversation' using errcode = '42501';
  end if;
  insert into public.conversation_state (conversation_id, user_id, muted)
  values (p_conversation, auth.uid(), coalesce(p_muted, false))
  on conflict (conversation_id, user_id) do update set muted = excluded.muted;
  if p_muted then
    delete from public.notifications where user_id = auth.uid() and group_key = 'chat:' || p_conversation and read_at is null;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- The live signal
-- ---------------------------------------------------------------------------
-- One private channel per person, 'inbox:<their id>', not one per conversation: Supabase only
-- checks who may listen when the channel is joined, so a channel per club would keep telling
-- somebody who has left. It carries the conversation's id and never a word of it.

create function app.chat_signal(p_conversation uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if to_regprocedure('realtime.send(jsonb, text, text, boolean)') is null then
    return;
  end if;
  perform realtime.send(jsonb_build_object('conversation', p_conversation), 'chat', 'inbox:' || p.id, true)
  from app.conversation_people(p_conversation) p (id)
  -- Nobody is listening who hasn't had the app or website open lately.
  join public.user_last_active a on a.user_id = p.id and a.active_at > now() - interval '1 day';
exception when others then
  raise warning 'chat signal failed: %', sqlerrm;
end;
$$;

create function app.chat_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'messages' then
    perform app.chat_signal(new.conversation_id);
  else
    perform app.chat_signal(m.conversation_id) from public.messages m where m.id = coalesce(new.message_id, old.message_id);
  end if;
  return null;
end;
$$;
create trigger messages_signal after insert or update on public.messages for each row execute function app.chat_changed();
create trigger message_reactions_signal after insert or delete on public.message_reactions for each row execute function app.chat_changed();

do $$
begin
  if to_regclass('realtime.messages') is not null then
    execute $policy$
      create policy "Hear about your own messages" on realtime.messages for select to authenticated
        using (realtime.topic() = 'inbox:' || (select auth.uid())::text and realtime.messages.extension = 'broadcast')
    $policy$;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reports
-- ---------------------------------------------------------------------------
-- What was said, kept with the report: the writer can take a message back, and a message on
-- its own often doesn't show what happened, so the five the reporter could read before it are
-- kept too. Gone with the report, with the writer's account, and 90 days after it is closed.

create table app.report_messages (
  report_id uuid not null references public.reports (id) on delete cascade,
  message_id uuid not null,
  author_id uuid not null references public.profiles (id) on delete cascade,
  author_name text not null,
  body text not null,
  sent_at timestamptz not null,
  primary key (report_id, message_id)
);
create index report_messages_author on app.report_messages (author_id);
alter table app.report_messages enable row level security;
revoke all on app.report_messages from public, anon, authenticated;

create or replace function app.reports_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.reporter_id := auth.uid();
  new.status := 'open';
  new.resolved_by := null;
  new.resolved_at := null;
  new.resolution_note := null;
  new.club_id := case new.subject_type::text
    when 'comment' then (select club_id from public.comments where id = new.subject_id)
    when 'meeting' then (select club_id from public.meetings where id = new.subject_id)
    when 'message' then (select c.club_id from public.messages m join public.conversations c on c.id = m.conversation_id where m.id = new.subject_id)
    -- Club-level reports go to app operators, not the club's own admins.
    else null
  end;

  if new.subject_type = 'comment' and new.club_id is null then
    raise exception 'unknown comment' using errcode = '23503';
  end if;
  if new.subject_type = 'meeting' and new.club_id is null then
    raise exception 'unknown meeting' using errcode = '23503';
  end if;
  if new.subject_type = 'user' and not exists (select 1 from public.profiles where id = new.subject_id) then
    raise exception 'unknown user' using errcode = '23503';
  end if;
  if new.subject_type = 'club' and not exists (select 1 from public.clubs where id = new.subject_id) then
    raise exception 'unknown club' using errcode = '23503';
  end if;
  -- Only a quote its reader shares, from a reader whose shelf the reporter can see.
  if new.subject_type::text = 'quote' and not exists (
    select 1 from public.quotes q
    where q.id = new.subject_id and q.visibility = 'shelf' and q.user_id in (select app.visible_readers())
  ) then
    raise exception 'unknown quote' using errcode = '23503';
  end if;
  -- Only a note the reporter can see: on their own page, or on a page whose library they can see.
  if new.subject_type::text = 'guestbook' and not exists (
    select 1 from public.guestbook_entries g
    where g.id = new.subject_id
      and (g.profile_id = auth.uid() or app.can_see_reader(g.profile_id))
  ) then
    raise exception 'unknown guestbook note' using errcode = '23503';
  end if;
  -- Only a note sent to the reporter that they can read: a recommendation, or a note at a
  -- spot they have reached (friend_notes_select withholds the rest).
  if new.subject_type::text = 'friend_note' and not exists (
    select 1 from public.friend_notes n where n.id = new.subject_id and n.recipient_id = auth.uid()
  ) then
    raise exception 'unknown note' using errcode = '23503';
  end if;
  -- Only somebody else's message, and one whose words the reporter can read.
  if new.subject_type::text = 'message' and not exists (
    select 1 from public.messages m
    where m.id = new.subject_id and m.kind = 'text' and m.author_id <> auth.uid()
      and app.can_read_conversation(m.conversation_id)
      and app.message_state(m, case when m.book_id is not null then app.chat_place(m.book_id) end) = 'open'
  ) then
    raise exception 'unknown message' using errcode = '23503';
  end if;
  -- You can only report what you can see.
  if new.club_id is not null and not app.is_club_member(new.club_id) then
    raise exception 'not a member of that club' using errcode = '42501';
  end if;
  return new;
end;
$$;

/**
 * Copies of a message's words, cleared once a day by pg_cron: a report's, 90 days after it is
 * settled, and a notification's, once it is too old to be sent (two days).
 */
create function app.clear_message_copies()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from app.report_messages s using public.reports r
  where r.id = s.report_id and r.status <> 'open' and r.resolved_at < now() - interval '90 days';
  update public.notifications set data = data - 'snippet'
  where app.is_message_kind(kind) and data ? 'snippet' and created_at < now() - interval '2 days';
$$;
revoke execute on function app.clear_message_copies() from public, anon, authenticated;

do $$
begin
  perform cron.schedule('aurora-message-copies', '23 9 * * *', 'select app.clear_message_copies()');
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;

create function app.reports_keep_messages()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into app.report_messages (report_id, message_id, author_id, author_name, body, sent_at)
  select new.id, m.id, m.author_id, app.display_name_of(m.author_id), m.body, m.created_at
  from public.messages r
  cross join lateral (
    select x.* from public.messages x
    where x.conversation_id = r.conversation_id and x.kind = 'text' and (x.created_at, x.id) <= (r.created_at, r.id)
      and app.message_state(x, case when x.book_id is not null then app.chat_place(x.book_id) end) = 'open'
    order by x.created_at desc, x.id desc
    limit 6
  ) m
  where r.id = new.subject_id;
  return null;
end;
$$;
create trigger reports_keep_messages after insert on public.reports
  for each row when (new.subject_type::text = 'message') execute function app.reports_keep_messages();

/** The words in a club's open message reports, for its admins. */
create function public.club_message_reports(p_club uuid)
returns table (report_id uuid, message_id uuid, author_name text, body text, hidden boolean, gone boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not app.is_club_admin(p_club) then
    raise exception 'only club admins can see reports' using errcode = '42501';
  end if;
  return query
  select r.id, s.message_id, s.author_name, s.body, m.hidden_at is not null, m.id is null or m.deleted_at is not null
  from public.reports r
  join app.report_messages s on s.report_id = r.id and s.message_id = r.subject_id
  left join public.messages m on m.id = s.message_id
  where r.club_id = p_club and r.status = 'open' and r.subject_type::text = 'message'
  order by r.created_at desc;
end;
$$;

create or replace function public.operator_reports(p_limit int default 100)
returns table (
  id uuid,
  subject_type text,
  subject_id uuid,
  reason text,
  details text,
  status text,
  resolution_note text,
  created_at timestamptz,
  reporter_name text,
  club_id uuid,
  club_name text,
  target_user_id uuid,
  target_name text,
  target_username text,
  content text,
  content_gone boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not app.is_operator() then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  return query
  select
    r.id,
    r.subject_type::text,
    r.subject_id,
    r.reason::text,
    r.details,
    r.status::text,
    r.resolution_note,
    r.created_at,
    rp.display_name,
    coalesce(r.club_id, cl.id),
    coalesce(rc.name, cl.name),
    t.id,
    t.display_name,
    t.username,
    case r.subject_type::text
      when 'comment' then nullif(c.body, '')
      when 'meeting' then concat_ws(' · ', m.title, m.location, m.video_url, m.notes)
      when 'club' then concat_ws(' · ', cl.name, cl.description)
      when 'user' then concat_ws(' · ', t.display_name, '@' || t.username, t.bio, pp.status_text, pp.theme_note)
      when 'quote' then concat_ws(' · ', qt.body, qt.note)
      when 'guestbook' then gb.body
      when 'friend_note' then fn.body
      -- As it was when it was reported, with what was said just before it.
      when 'message' then (
        select max(s.body) filter (where s.message_id = r.subject_id)
          || coalesce(E'\n\nJust before it:\n' || string_agg(s.author_name || ': ' || s.body, E'\n' order by s.sent_at) filter (where s.message_id <> r.subject_id), '')
        from app.report_messages s where s.report_id = r.id
      )
    end,
    case r.subject_type::text
      when 'comment' then c.id is null or c.deleted_at is not null
      when 'meeting' then m.id is null
      when 'club' then cl.id is null
      when 'user' then t.id is null
      when 'quote' then qt.id is null
      when 'guestbook' then gb.id is null
      when 'friend_note' then fn.id is null
      when 'message' then msg.id is null or msg.deleted_at is not null
    end
  from public.reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.clubs rc on rc.id = r.club_id
  left join public.comments c on r.subject_type::text = 'comment' and c.id = r.subject_id
  left join public.meetings m on r.subject_type::text = 'meeting' and m.id = r.subject_id
  left join public.clubs cl on r.subject_type::text = 'club' and cl.id = r.subject_id
  left join public.quotes qt on r.subject_type::text = 'quote' and qt.id = r.subject_id
  left join public.guestbook_entries gb on r.subject_type::text = 'guestbook' and gb.id = r.subject_id
  left join public.friend_notes fn on r.subject_type::text = 'friend_note' and fn.id = r.subject_id
  left join public.messages msg on r.subject_type::text = 'message' and msg.id = r.subject_id
  left join public.profiles t on t.id = case r.subject_type::text
    when 'user' then r.subject_id
    when 'comment' then c.author_id
    when 'meeting' then m.created_by
    when 'club' then cl.created_by
    when 'quote' then qt.user_id
    when 'guestbook' then gb.author_id
    when 'friend_note' then fn.author_id
    when 'message' then msg.author_id
  end
  left join public.profile_pages pp on r.subject_type::text = 'user' and pp.user_id = r.subject_id
  order by (r.status = 'open') desc, r.created_at desc
  limit greatest(1, least(p_limit, 500));
end;
$$;

create or replace function public.operator_resolve_report(p_report uuid, p_action text, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.reports;
  v_status public.report_status;
  v_note text;
begin
  if not app.is_operator() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select * into r from public.reports where id = p_report;
  if not found then
    raise exception 'unknown report' using errcode = '23503';
  end if;

  if p_action = 'dismiss' then
    v_status := 'dismissed';
    v_note := p_note;
  elsif p_action = 'handled' then
    v_status := 'actioned';
    v_note := p_note;
  elsif p_action = 'suspended' then
    v_status := 'actioned';
    v_note := coalesce(p_note, 'Account suspended');
  elsif p_action = 'remove' then
    v_status := 'actioned';
    v_note := coalesce(p_note, 'Content removed');
    if r.subject_type::text = 'comment' then
      perform set_config('app.operator_removing', r.subject_id::text, true);
      update public.comments set body = '', deleted_at = now()
      where id = r.subject_id and deleted_at is null;
      perform set_config('app.operator_removing', '', true);
    elsif r.subject_type::text = 'meeting' then
      delete from public.meetings where id = r.subject_id;
    elsif r.subject_type::text = 'club' then
      delete from public.clubs where id = r.subject_id;
    elsif r.subject_type::text = 'quote' then
      delete from public.quotes where id = r.subject_id;
    elsif r.subject_type::text = 'guestbook' then
      delete from public.guestbook_entries where id = r.subject_id;
    elsif r.subject_type::text = 'friend_note' then
      delete from public.friend_notes where id = r.subject_id;
    elsif r.subject_type::text = 'message' then
      update public.messages set body = null, deleted_at = now(), edited_at = null where id = r.subject_id and deleted_at is null;
      delete from public.message_reactions where message_id = r.subject_id;
    else
      raise exception 'nothing to remove for a person' using errcode = '22023';
    end if;
  else
    raise exception 'unknown action' using errcode = '22023';
  end if;

  update public.reports
  set status = v_status, resolution_note = left(v_note, 2000), resolved_by = auth.uid(), resolved_at = now()
  where status = 'open'
    and (id = r.id or (subject_type = r.subject_type and subject_id = r.subject_id));

  -- Nothing left to look at: clear the operators' "new report" notifications.
  if not exists (select 1 from public.reports where status = 'open') then
    update public.notifications set read_at = coalesce(read_at, now()) where kind = 'report';
  end if;
end;
$$;

do $$
declare
  f regprocedure;
begin
  foreach f in array array[
    'app.app_has_messages(text)', 'app.conversation_people(uuid)', 'app.messages_notify()', 'app.messages_unsay()',
    'app.chat_forget_notifications()', 'app.chat_signal(uuid)', 'app.chat_changed()', 'app.reports_keep_messages()'
  ]::regprocedure[] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end;
$$;
revoke execute on function public.club_message_reports(uuid) from public, anon;
grant execute on function public.club_message_reports(uuid) to authenticated;
