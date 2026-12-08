-- Meetings with RSVPs, and spoiler-safe club discussion.

-- ---------------------------------------------------------------------------
-- Meetings
-- ---------------------------------------------------------------------------

create table public.meetings (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  club_book_id uuid references public.club_books (id) on delete set null,
  title text not null,
  starts_at timestamptz not null,
  ends_at timestamptz,
  -- IANA zone the organiser chose (e.g. America/New_York), for display and .ics export.
  timezone text not null,
  location text,
  video_url text,
  notes text,
  created_by uuid references public.profiles (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint meetings_title_length check (char_length(trim(title)) between 1 and 120),
  constraint meetings_time_order check (ends_at is null or ends_at > starts_at),
  constraint meetings_timezone_length check (char_length(timezone) between 1 and 64),
  constraint meetings_location_length check (location is null or char_length(location) <= 300),
  constraint meetings_video_https check (video_url is null or video_url ~ '^https://'),
  constraint meetings_notes_length check (notes is null or char_length(notes) <= 4000)
);

create index meetings_club_starts_idx on public.meetings (club_id, starts_at);

create trigger meetings_touch before update on public.meetings
  for each row execute function app.touch_updated_at();

-- A meeting's book must belong to the same club.
create function app.meetings_check_book()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.club_book_id is not null and not exists (
    select 1 from public.club_books cb where cb.id = new.club_book_id and cb.club_id = new.club_id
  ) then
    raise exception 'club_book_id must belong to the same club' using errcode = '23503';
  end if;
  return new;
end;
$$;

create trigger meetings_check_book before insert or update on public.meetings
  for each row execute function app.meetings_check_book();

create table public.meeting_rsvps (
  meeting_id uuid not null references public.meetings (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  response public.rsvp_response not null,
  updated_at timestamptz not null default now(),
  primary key (meeting_id, user_id)
);

create trigger meeting_rsvps_touch before update on public.meeting_rsvps
  for each row execute function app.touch_updated_at();

create function app.meeting_club(p_meeting uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select club_id from public.meetings where id = p_meeting;
$$;

-- ---------------------------------------------------------------------------
-- Discussion. Every comment is anchored to a position in the book; members only
-- see comments at or behind their own position (unless they turn the shield off).
-- ---------------------------------------------------------------------------

create table public.comments (
  id uuid primary key default gen_random_uuid(),
  club_book_id uuid not null references public.club_books (id) on delete cascade,
  -- Denormalised from club_books by trigger, for RLS.
  club_id uuid not null references public.clubs (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  author_id uuid references public.profiles (id) on delete set null default auth.uid(),
  parent_id uuid references public.comments (id) on delete cascade,
  body text not null,
  anchor_percent numeric(5, 2) not null default 0,
  anchor_label text,
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  deleted_at timestamptz,
  hidden_at timestamptz,
  hidden_by uuid references public.profiles (id) on delete set null,
  constraint comments_body check (
    (deleted_at is null and char_length(trim(body)) between 1 and 4000)
    or (deleted_at is not null and body = '')
  ),
  constraint comments_anchor_range check (anchor_percent between 0 and 100),
  constraint comments_anchor_label_length check (anchor_label is null or char_length(anchor_label) <= 200)
);

create index comments_thread_idx on public.comments (club_book_id, anchor_percent, created_at);
create index comments_parent_idx on public.comments (parent_id);

create function app.comments_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent public.comments%rowtype;
begin
  select cb.club_id, cb.book_id into new.club_id, new.book_id
  from public.club_books cb where cb.id = new.club_book_id;
  if new.club_id is null then
    raise exception 'unknown club book' using errcode = '23503';
  end if;

  if new.parent_id is not null then
    select * into v_parent from public.comments where id = new.parent_id;
    if not found or v_parent.club_book_id <> new.club_book_id then
      raise exception 'reply must be in the same discussion' using errcode = '23503';
    end if;
    -- A reply is never less spoilery than what it replies to.
    new.anchor_percent := greatest(new.anchor_percent, v_parent.anchor_percent);
  end if;

  new.author_id := auth.uid();
  new.edited_at := null;
  new.deleted_at := null;
  new.hidden_at := null;
  new.hidden_by := null;
  return new;
end;
$$;

create trigger comments_fill before insert on public.comments
  for each row execute function app.comments_fill();

-- Authors may edit or delete their text; club admins may hide/unhide. Nothing else changes.
create function app.comments_guard_update()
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

create trigger comments_guard_update before update on public.comments
  for each row execute function app.comments_guard_update();

-- "N comments further ahead" without revealing them.
create function public.discussion_summary(p_club_book uuid)
returns table (visible_count bigint, locked_count bigint, viewer_percent numeric, next_locked_percent numeric)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_club uuid;
  v_book uuid;
  v_pos numeric;
begin
  select club_id, book_id into v_club, v_book from public.club_books where id = p_club_book;
  if v_club is null or not app.is_club_member(v_club) then
    return;
  end if;
  v_pos := app.viewer_position(v_book);
  return query
    select
      count(*) filter (where c.anchor_percent <= v_pos or c.author_id = auth.uid()),
      count(*) filter (where c.anchor_percent > v_pos and c.author_id is distinct from auth.uid()),
      v_pos,
      min(c.anchor_percent) filter (where c.anchor_percent > v_pos and c.author_id is distinct from auth.uid())
    from public.comments c
    where c.club_book_id = p_club_book
      and c.deleted_at is null
      and c.hidden_at is null
      and not app.is_blocked_pair(auth.uid(), c.author_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.meetings enable row level security;
alter table public.meeting_rsvps enable row level security;
alter table public.comments enable row level security;

create policy meetings_select on public.meetings for select to authenticated
  using (app.is_club_member(club_id));
create policy meetings_insert_admin on public.meetings for insert to authenticated
  with check (app.is_club_admin(club_id) and created_by = auth.uid());
create policy meetings_update_admin on public.meetings for update to authenticated
  using (app.is_club_admin(club_id)) with check (app.is_club_admin(club_id));
create policy meetings_delete_admin on public.meetings for delete to authenticated
  using (app.is_club_admin(club_id));

create policy rsvps_select on public.meeting_rsvps for select to authenticated
  using (app.is_club_member(app.meeting_club(meeting_id)));
create policy rsvps_insert_own on public.meeting_rsvps for insert to authenticated
  with check (user_id = auth.uid() and app.is_club_member(app.meeting_club(meeting_id)));
create policy rsvps_update_own on public.meeting_rsvps for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy rsvps_delete_own on public.meeting_rsvps for delete to authenticated
  using (user_id = auth.uid());

-- The spoiler gate, enforced in the database for web and native alike.
create policy comments_select on public.comments for select to authenticated
  using (
    app.is_club_member(club_id)
    and (
      author_id = auth.uid()
      or (
        anchor_percent <= app.viewer_position(book_id)
        and not app.is_blocked_pair(auth.uid(), author_id)
        and (hidden_at is null or app.is_club_admin(club_id))
      )
    )
  );
create policy comments_insert_member on public.comments for insert to authenticated
  with check (app.is_club_member(club_id) and author_id = auth.uid());
create policy comments_update on public.comments for update to authenticated
  using (author_id = auth.uid() or app.is_club_admin(club_id));
-- Hard deletes are for the service role; authors soft-delete by setting deleted_at.

revoke execute on function public.discussion_summary(uuid) from public, anon;
grant execute on function public.discussion_summary(uuid) to authenticated;
