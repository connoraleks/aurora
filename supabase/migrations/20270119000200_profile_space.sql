-- Profile as your own space (the MySpace-style batch, Connor 2026-12-15):
--   * a status line under your name ("away message"), gone after 7 days unless pinned;
--   * a theme for your page: backdrop, accent color and heading font, from fixed presets;
--   * a theme book (your "profile song"): one book shown big, with a line about it;
--   * Top 8 Books: up to eight all-time favorites, in your order;
--   * a guestbook: friends leave short notes on your page.
--
-- profile_pages and top_books are readable only by their owner. Everyone else reads them
-- through profile_space(), which hides the lot across a block and the books (Top 8, theme
-- book) from people who can't see the reader's library, the same rule as the bookcase.

-- ---------------------------------------------------------------------------
-- Your page's settings
-- ---------------------------------------------------------------------------

create table public.profile_pages (
  user_id uuid primary key default auth.uid() references public.profiles (id) on delete cascade,
  status_text text,
  status_set_at timestamptz,
  status_pinned boolean not null default false,
  backdrop text not null default 'glow',
  accent text not null default 'cream',
  heading_font text not null default 'serif',
  theme_book_id uuid references public.books (id) on delete set null,
  theme_note text,
  updated_at timestamptz not null default now(),
  constraint profile_pages_status_length check (status_text is null or char_length(status_text) between 1 and 80),
  constraint profile_pages_note_length check (theme_note is null or char_length(theme_note) between 1 and 140),
  constraint profile_pages_backdrop check (backdrop in ('glow', 'library', 'rain', 'night', 'meadow', 'sunset')),
  constraint profile_pages_accent check (accent in ('cream', 'rose', 'amber', 'sage', 'sky', 'lilac')),
  constraint profile_pages_font check (heading_font in ('serif', 'sans', 'rounded', 'mono'))
);

alter table public.profile_pages enable row level security;

create policy profile_pages_select_own on public.profile_pages for select to authenticated
  using (user_id = auth.uid());
create policy profile_pages_insert_own on public.profile_pages for insert to authenticated
  with check (user_id = auth.uid());
create policy profile_pages_update_own on public.profile_pages for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

grant select, insert, update on public.profile_pages to authenticated;
grant all on public.profile_pages to service_role;

-- Tidy the text and date the status line: a new or changed status starts its 7 days now.
create function app.profile_pages_fill()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.status_text := nullif(btrim(regexp_replace(coalesce(new.status_text, ''), '\s+', ' ', 'g')), '');
  new.theme_note := nullif(btrim(coalesce(new.theme_note, '')), '');
  if new.status_text is null then
    new.status_set_at := null;
    new.status_pinned := false;
  elsif tg_op = 'INSERT' or new.status_text is distinct from old.status_text then
    new.status_set_at := now();
  else
    new.status_set_at := old.status_set_at;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create trigger profile_pages_fill before insert or update on public.profile_pages
  for each row execute function app.profile_pages_fill();

-- ---------------------------------------------------------------------------
-- Top 8 Books
-- ---------------------------------------------------------------------------

create table public.top_books (
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  position smallint not null,
  primary key (user_id, position),
  constraint top_books_one_each unique (user_id, book_id),
  constraint top_books_position check (position between 1 and 8)
);

alter table public.top_books enable row level security;

create policy top_books_select_own on public.top_books for select to authenticated
  using (user_id = auth.uid());
create policy top_books_insert_own on public.top_books for insert to authenticated
  with check (user_id = auth.uid());
create policy top_books_delete_own on public.top_books for delete to authenticated
  using (user_id = auth.uid());

grant select, insert, delete on public.top_books to authenticated;
grant all on public.top_books to service_role;

/** Replaces your Top 8 with these books, in this order (duplicates dropped, at most 8). */
create function public.set_top_books(p_books uuid[])
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_books uuid[];
begin
  if v_me is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select coalesce(array_agg(id order by first_at), '{}') into v_books
  from (
    select id, min(n) as first_at
    from unnest(coalesce(p_books, '{}')) with ordinality as t (id, n)
    where id is not null
    group by id
  ) d;
  if cardinality(v_books) > 8 then
    raise exception 'at most 8 books' using errcode = '22023';
  end if;
  delete from public.top_books where user_id = v_me;
  insert into public.top_books (user_id, book_id, position)
  select v_me, id, n::smallint from unnest(v_books) with ordinality as t (id, n);
end;
$$;

revoke execute on function public.set_top_books(uuid[]) from public, anon;
grant execute on function public.set_top_books(uuid[]) to authenticated;

-- ---------------------------------------------------------------------------
-- What a profile shows
-- ---------------------------------------------------------------------------

-- A book as a profile shows it: the reader's own cover art for their copy when they chose one.
create function app.profile_book_json(p_user uuid, p_book uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', b.id,
    'title', b.title,
    'authors', to_jsonb(b.authors),
    'cover_url', coalesce(ub.cover_url, b.cover_url)
  )
  from public.books b
  left join public.user_books ub on ub.user_id = p_user and ub.book_id = b.id
  where b.id = p_book
  limit 1;
$$;

revoke execute on function app.profile_book_json(uuid, uuid) from public, anon;

/**
 * Someone's page: status line (while it's fresh or pinned), theme, Top 8 and theme book.
 * Nothing across a block; no books for people who can't see their library.
 */
create function public.profile_space(p_user uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_page public.profile_pages;
  v_books boolean;
begin
  if v_me is null or p_user is null then
    return null;
  end if;
  if p_user <> v_me and app.is_blocked_pair(v_me, p_user) then
    return null;
  end if;
  if not exists (select 1 from public.profiles where id = p_user) then
    return null;
  end if;
  select * into v_page from public.profile_pages where user_id = p_user;
  v_books := app.can_see_reader(p_user);
  return jsonb_build_object(
    'status', case
      when v_page.status_text is not null and (v_page.status_pinned or v_page.status_set_at > now() - interval '7 days')
        then jsonb_build_object('text', v_page.status_text, 'set_at', v_page.status_set_at, 'pinned', v_page.status_pinned)
    end,
    'theme', jsonb_build_object(
      'backdrop', coalesce(v_page.backdrop, 'glow'),
      'accent', coalesce(v_page.accent, 'cream'),
      'font', coalesce(v_page.heading_font, 'serif')
    ),
    'shows_books', v_books,
    'top_books', case when v_books then coalesce((
      select jsonb_agg(app.profile_book_json(p_user, t.book_id) order by t.position)
      from public.top_books t where t.user_id = p_user
    ), '[]'::jsonb) else '[]'::jsonb end,
    'theme_book', case when v_books and v_page.theme_book_id is not null
      then app.profile_book_json(p_user, v_page.theme_book_id) || jsonb_build_object('note', v_page.theme_note)
    end
  );
end;
$$;

revoke execute on function public.profile_space(uuid) from public, anon;
grant execute on function public.profile_space(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Guestbook
-- ---------------------------------------------------------------------------

create table public.guestbook_entries (
  id uuid primary key default gen_random_uuid(),
  -- Whose page the note is on.
  profile_id uuid not null references public.profiles (id) on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now(),
  constraint guestbook_body_length check (char_length(body) between 1 and 280)
);

create index guestbook_entries_profile on public.guestbook_entries (profile_id, created_at desc);
create index guestbook_entries_author on public.guestbook_entries (author_id, created_at desc);

alter table public.guestbook_entries enable row level security;

-- The note's author always. Otherwise only while the owner and the author aren't blocked
-- either way: the owner, and people who can see the owner's library, minus notes from
-- anyone they've blocked themselves (or who blocked them).
create policy guestbook_select on public.guestbook_entries for select to authenticated
  using (
    author_id = auth.uid()
    or (
      not app.is_blocked_pair(profile_id, author_id)
      and (
        profile_id = auth.uid()
        or (app.can_see_reader(profile_id) and not app.is_blocked_pair(auth.uid(), author_id))
      )
    )
  );
-- Only friends sign, and never their own page.
create policy guestbook_insert_friends on public.guestbook_entries for insert to authenticated
  with check (
    author_id = auth.uid()
    and profile_id <> auth.uid()
    and app.are_friends(auth.uid(), profile_id)
    and not app.is_blocked_pair(auth.uid(), profile_id)
  );
-- The owner tidies their page; authors take back their own notes.
create policy guestbook_delete on public.guestbook_entries for delete to authenticated
  using (profile_id = auth.uid() or author_id = auth.uid());

grant select, insert, delete on public.guestbook_entries to authenticated;
grant all on public.guestbook_entries to service_role;

create function app.guestbook_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.author_id := auth.uid();
  new.created_at := now();
  new.body := btrim(new.body);
  -- Plenty for a friendly day; stops a flood.
  if (select count(*) from public.guestbook_entries
      where author_id = new.author_id and created_at > now() - interval '1 day') >= 30 then
    raise exception 'guestbook_rate_limit' using errcode = 'P0001',
      hint = 'You''ve left a lot of notes today. Try again tomorrow.';
  end if;
  return new;
end;
$$;

create trigger guestbook_fill before insert on public.guestbook_entries
  for each row execute function app.guestbook_fill();

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report',
  'club_invite',
  'duel_challenge', 'duel_accepted', 'duel_result',
  'club_quest',
  'feedback',
  'guestbook'
));

-- Guestbook notes follow the "Friends and invites" settings group.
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
    when p_kind in ('friend_request', 'friend_accepted', 'club_invite', 'guestbook') or p_kind like 'duel_%' then 'friends'
    when p_kind = 'cheer' then 'cheers'
    else 'clubs'
  end;
$$;

create function app.notify_guestbook()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    delete from public.notifications where kind = 'guestbook' and subject_id = old.id and read_at is null;
    return old;
  end if;
  begin
    -- Unread notes fold into one ("Sam and 2 others signed your guestbook").
    perform app.notify(
      new.profile_id, 'guestbook', new.author_id, null, new.id,
      jsonb_build_object(
        'snippet', left(new.body, 140),
        'profile_username', (select username from public.profiles where id = new.profile_id)
      ),
      'guestbook'
    );
  exception when others then
    raise warning 'guestbook notification failed: %', sqlerrm;
  end;
  return new;
end;
$$;

create trigger guestbook_notify after insert or delete on public.guestbook_entries
  for each row execute function app.notify_guestbook();

-- ---------------------------------------------------------------------------
-- Reports: guestbook notes and what people write on their page go to operators
-- ---------------------------------------------------------------------------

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
  new.club_id := case new.subject_type
    when 'comment' then (select club_id from public.comments where id = new.subject_id)
    when 'meeting' then (select club_id from public.meetings where id = new.subject_id)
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
  -- You can only report what you can see.
  if new.club_id is not null and not app.is_club_member(new.club_id) then
    raise exception 'not a member of that club' using errcode = '42501';
  end if;
  return new;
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
    end,
    case r.subject_type::text
      when 'comment' then c.id is null or c.deleted_at is not null
      when 'meeting' then m.id is null
      when 'club' then cl.id is null
      when 'user' then t.id is null
      when 'quote' then qt.id is null
      when 'guestbook' then gb.id is null
    end
  from public.reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.clubs rc on rc.id = r.club_id
  left join public.comments c on r.subject_type::text = 'comment' and c.id = r.subject_id
  left join public.meetings m on r.subject_type::text = 'meeting' and m.id = r.subject_id
  left join public.clubs cl on r.subject_type::text = 'club' and cl.id = r.subject_id
  left join public.quotes qt on r.subject_type::text = 'quote' and qt.id = r.subject_id
  left join public.guestbook_entries gb on r.subject_type::text = 'guestbook' and gb.id = r.subject_id
  left join public.profiles t on t.id = case r.subject_type::text
    when 'user' then r.subject_id
    when 'comment' then c.author_id
    when 'meeting' then m.created_by
    when 'club' then cl.created_by
    when 'quote' then qt.user_id
    when 'guestbook' then gb.author_id
  end
  left join public.profile_pages pp on r.subject_type::text = 'user' and pp.user_id = r.subject_id
  order by (r.status = 'open') desc, r.created_at desc
  limit greatest(1, least(p_limit, 500));
end;
$$;

/**
 * Close a report. As before (dismiss / handled / suspended / remove); `remove` now also
 * takes down a reported guestbook note.
 */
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
