-- Operator inbox for reports (App Store guideline 1.2: the developer acts on reports of
-- objectionable content promptly, removing the content and ejecting the person).
--
-- Until now a report was only visible to the admins of the club it happened in, and a
-- report about a person or a whole club was visible to nobody. Operators (the people who
-- run Book Worms) now:
--   * get a notification for every report, always pushed and emailed;
--   * see every report with what it's about, through public.operator_reports();
--   * close it, remove the content, or record a suspension, through
--     public.operator_resolve_report().
-- Operators aren't members of the clubs involved, so both functions are security definer and
-- check app.is_operator() themselves; no table policy changes.

create table app.operators (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  added_at timestamptz not null default now()
);

alter table app.operators enable row level security;
revoke all on app.operators from public, anon, authenticated;

create function app.is_operator(p_user uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user is not null and exists (select 1 from app.operators o where o.user_id = p_user);
$$;

revoke execute on function app.is_operator(uuid) from public, anon;
grant execute on function app.is_operator(uuid) to authenticated, service_role;

/** Whether the signed-in person runs Book Worms (shows the Reports inbox link). */
create function public.is_operator()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app.is_operator(auth.uid());
$$;

revoke execute on function public.is_operator() from public, anon;
grant execute on function public.is_operator() to authenticated;

-- The owner's account, matched by a hash of its sign-in email so the address isn't written
-- here. Also applied when that account is created or changes email later.
create function app.operator_email_matches(p_email text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_email is not null
    and encode(sha256(convert_to(lower(trim(p_email)), 'UTF8')), 'hex')
        = '39e92254ba7bf53556b7eed7c6706f144ddb648378be4b2bd3fe636eb605d223';
$$;

insert into app.operators (user_id)
select p.id from public.profiles p join auth.users u on u.id = p.id
where app.operator_email_matches(u.email::text)
on conflict do nothing;

create function app.operators_from_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if app.operator_email_matches((select u.email::text from auth.users u where u.id = new.id)) then
    insert into app.operators (user_id) values (new.id) on conflict do nothing;
  end if;
  return new;
end;
$$;

create trigger profiles_operator after insert on public.profiles
  for each row execute function app.operators_from_profile();

-- ---------------------------------------------------------------------------
-- Notify operators of every report
-- ---------------------------------------------------------------------------

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report'
));

create function app.notify_report()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_operator uuid;
begin
  for v_operator in select user_id from app.operators loop
    -- No actor: an operator hears about a report whoever made it (even themselves, or
    -- someone they've blocked), and the reporter's name stays out of the notification.
    perform app.notify(
      v_operator, 'report', null, null, new.id,
      jsonb_build_object('reason', new.reason::text, 'subject_type', new.subject_type::text),
      'report'
    );
  end loop;
  return new;
end;
$$;

create trigger reports_notify after insert on public.reports
  for each row execute function app.notify_report();

-- ---------------------------------------------------------------------------
-- The inbox
-- ---------------------------------------------------------------------------

/**
 * Every report, open ones first, with what it's about and who is responsible for it
 * (the person reported, or the author of the comment, meeting or club).
 */
create function public.operator_reports(p_limit int default 100)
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
    case r.subject_type
      when 'comment' then nullif(c.body, '')
      when 'meeting' then concat_ws(' · ', m.title, m.location, m.video_url, m.notes)
      when 'club' then concat_ws(' · ', cl.name, cl.description)
      when 'user' then concat_ws(' · ', t.display_name, '@' || t.username, t.bio)
    end,
    case r.subject_type
      when 'comment' then c.id is null or c.deleted_at is not null
      when 'meeting' then m.id is null
      when 'club' then cl.id is null
      when 'user' then t.id is null
    end
  from public.reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.clubs rc on rc.id = r.club_id
  left join public.comments c on r.subject_type = 'comment' and c.id = r.subject_id
  left join public.meetings m on r.subject_type = 'meeting' and m.id = r.subject_id
  left join public.clubs cl on r.subject_type = 'club' and cl.id = r.subject_id
  left join public.profiles t on t.id = case r.subject_type
    when 'user' then r.subject_id
    when 'comment' then c.author_id
    when 'meeting' then m.created_by
    when 'club' then cl.created_by
  end
  order by (r.status = 'open') desc, r.created_at desc
  limit greatest(1, least(p_limit, 500));
end;
$$;

revoke execute on function public.operator_reports(int) from public, anon;
grant execute on function public.operator_reports(int) to authenticated;

create function public.operator_open_report_count()
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select case when app.is_operator()
    then (select count(*)::int from public.reports where status = 'open')
    else 0
  end;
$$;

revoke execute on function public.operator_open_report_count() from public, anon;
grant execute on function public.operator_open_report_count() to authenticated;

-- Same guard as before, plus: an operator removing a reported comment.
create or replace function app.comments_guard_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_is_author boolean := old.author_id = auth.uid();
  v_is_admin boolean := app.is_club_admin(old.club_id);
begin
  if auth.uid() is null then
    return new; -- service role / maintenance
  end if;

  -- delete_my_account(): the author's (or hiding admin's) profile is going away and the
  -- foreign keys are clearing it. Let exactly that through.
  if current_setting('app.deleting_account', true) = auth.uid()::text
     and (new.author_id is null and old.author_id = auth.uid()
          or new.hidden_by is null and old.hidden_by = auth.uid()) then
    return new;
  end if;

  -- operator_resolve_report(): removing exactly this comment.
  if current_setting('app.operator_removing', true) = old.id::text and app.is_operator() then
    return new;
  end if;

  if (new.club_book_id, new.club_id, new.book_id, new.author_id, new.parent_id, new.created_at)
     is distinct from (old.club_book_id, old.club_id, old.book_id, old.author_id, old.parent_id, old.created_at) then
    raise exception 'cannot move a comment' using errcode = '42501';
  end if;

  if (new.hidden_at, new.hidden_by) is distinct from (old.hidden_at, old.hidden_by) then
    if not v_is_admin then
      raise exception 'only club admins can hide comments' using errcode = '42501';
    end if;
    new.hidden_by := case when new.hidden_at is null then null else auth.uid() end;
  end if;

  if (new.body, new.anchor_percent, new.anchor_label, new.deleted_at)
     is distinct from (old.body, old.anchor_percent, old.anchor_label, old.deleted_at) then
    if not v_is_author then
      raise exception 'only the author can edit a comment' using errcode = '42501';
    end if;
    if old.deleted_at is not null then
      raise exception 'comment was deleted' using errcode = '42501';
    end if;
    if new.deleted_at is not null then
      new.body := '';
    elsif new.body is distinct from old.body then
      new.edited_at := now();
    end if;
    -- Editing can only make a comment more hidden, never leak it earlier.
    new.anchor_percent := greatest(new.anchor_percent, old.anchor_percent);
  end if;

  return new;
end;
$$;

/**
 * Close a report.
 *   dismiss   nothing wrong
 *   handled   dealt with some other way
 *   remove    take the content down: a comment is deleted (replies stay), a meeting or a
 *             club is deleted. A person has no content of their own to remove.
 *   suspended the account was suspended (the website does that with the auth admin API,
 *             then records it here)
 * Every other open report about the same thing is closed with it.
 */
create function public.operator_resolve_report(p_report uuid, p_action text, p_note text default null)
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
    if r.subject_type = 'comment' then
      perform set_config('app.operator_removing', r.subject_id::text, true);
      update public.comments set body = '', deleted_at = now()
      where id = r.subject_id and deleted_at is null;
      perform set_config('app.operator_removing', '', true);
    elsif r.subject_type = 'meeting' then
      delete from public.meetings where id = r.subject_id;
    elsif r.subject_type = 'club' then
      delete from public.clubs where id = r.subject_id;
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

revoke execute on function public.operator_resolve_report(uuid, text, text) from public, anon;
grant execute on function public.operator_resolve_report(uuid, text, text) to authenticated;
