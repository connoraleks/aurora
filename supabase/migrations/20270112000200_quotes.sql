-- Saved quotes: a passage from a book, where it is in the book, an optional note, and who
-- can see it. Saved from the iPhone reader's text selection or typed in by hand, so every
-- way of reading (paper, Kindle, audio) can keep quotes.
--
-- GROUND RULE: no book files. A quote is a short passage (1,000 characters at most, 100
-- quotes a book), kept because its reader chose it. Highlights stay on the phone.
--
-- Who sees a quote: its reader always; otherwise whoever can see that reader's shelf
-- (app.visible_readers: privacy setting, never across a block), unless it is "Only me".
--
-- Spoilers, by where the person looking is in that book (any edition of it):
--   past the quote, finished, or spoiler shield off   the quote
--   reading it (or a club of theirs is, right now)
--     and not there yet                               nothing: the row is withheld, so the
--                                                     text never reaches their device
--   hasn't started it                                 the quote; the apps cover it until
--                                                     tapped, since looking is their choice
-- That is the same comparison that locks club discussion (comments_select), enforced here
-- in quotes_select so it holds for the website, the iPhone app and any other client.

create table public.quotes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  book_id uuid not null references public.books (id) on delete cascade,
  body text not null,
  -- The reader's own words about it.
  note text,
  -- Where it is in the book. A quote others can see must have one.
  percent numeric(5, 2),
  -- "Chapter 12" or "p. 214": shown beside the percent, never used for the lock.
  place_label text,
  visibility text not null default 'shelf',
  -- Up to three favourites lead the reader's profile.
  pinned_at timestamptz,
  source text not null default 'manual',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint quotes_body_length check (char_length(body) between 1 and 1000 and body = btrim(body)),
  constraint quotes_note_length check (note is null or char_length(note) between 1 and 500),
  constraint quotes_percent_range check (percent is null or percent between 0 and 100),
  constraint quotes_place_label_length check (place_label is null or char_length(place_label) between 1 and 200),
  constraint quotes_visibility check (visibility in ('shelf', 'private')),
  constraint quotes_source check (source in ('manual', 'reader')),
  constraint quotes_shared_has_place check (visibility = 'private' or percent is not null),
  constraint quotes_pinned_is_shared check (pinned_at is null or visibility = 'shelf')
);

create index quotes_user_idx on public.quotes (user_id, created_at desc);
create index quotes_book_idx on public.quotes (book_id);

create trigger quotes_touch before update on public.quotes
  for each row execute function app.touch_updated_at();

create function app.quotes_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_was_pinned boolean := false;
begin
  if tg_op = 'UPDATE' then
    if (new.user_id, new.book_id, new.created_at, new.source)
       is distinct from (old.user_id, old.book_id, old.created_at, old.source) then
      raise exception 'cannot move a quote' using errcode = '42501';
    end if;
  elsif (select count(*) from public.quotes q where q.user_id = new.user_id and q.book_id = new.book_id) >= 100 then
    raise exception 'A book can have 100 quotes at most.' using errcode = '23514';
  end if;

  -- "Only me" takes a quote off the profile's favourites.
  if new.visibility = 'private' then
    new.pinned_at := null;
  end if;

  if new.pinned_at is not null then
    if tg_op = 'UPDATE' then
      v_was_pinned := old.pinned_at is not null;
    end if;
    if not v_was_pinned
       and (select count(*) from public.quotes q
            where q.user_id = new.user_id and q.pinned_at is not null and q.id <> new.id) >= 3 then
      raise exception 'Three quotes can be pinned. Unpin one first.' using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

create trigger quotes_guard before insert or update on public.quotes
  for each row execute function app.quotes_guard();

-- ---------------------------------------------------------------------------
-- Where the person looking is, per book
-- ---------------------------------------------------------------------------

/** The key that says two catalog rows are the same book (any edition of it). */
create function app.book_key(p_book uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select app.book_match_key(b.open_library_id, b.title, b.authors) from public.books b where b.id = p_book;
$$;

/**
 * Every book the signed-in reader has started, or that a club of theirs is reading right
 * now, with how far they may see in it: their place, or 100 once they have finished it or
 * turned the spoiler shield off for it. A book that isn't listed is one they haven't
 * started. Worked out once per statement; policies look quotes up in it by app.book_key.
 */
create function app.my_book_positions()
returns table (k text, pos numeric)
language sql
stable
security definer
set search_path = ''
as $$
  with places as (
    select app.book_match_key(b.open_library_id, b.title, b.authors) as k,
      case when not ub.spoiler_shield or ub.status = 'finished' then 100 else ub.progress_percent end as pos
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = auth.uid()
      and (ub.status <> 'want_to_read' or ub.progress_percent > 0 or not ub.spoiler_shield)
    union all
    -- A club's current book counts as being read, from the first page.
    select app.book_match_key(b.open_library_id, b.title, b.authors), 0
    from public.club_memberships m
    join public.club_books cb on cb.club_id = m.club_id and cb.status = 'current'
    join public.books b on b.id = cb.book_id
    where m.user_id = auth.uid()
  )
  select p.k, max(p.pos) from places p where p.k is not null group by p.k;
$$;

revoke execute on function app.book_key(uuid) from public, anon;
grant execute on function app.book_key(uuid) to authenticated;
revoke execute on function app.my_book_positions() from public, anon;
grant execute on function app.my_book_positions() to authenticated;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.quotes enable row level security;

create policy quotes_select on public.quotes for select to authenticated
  using (
    user_id = auth.uid()
    or (
      visibility = 'shelf'
      and user_id in (select app.visible_readers())
      -- The spoiler lock. No row in my_book_positions: not started, so not locked.
      and percent <= coalesce((select p.pos from app.my_book_positions() p where p.k = app.book_key(book_id)), 100)
    )
  );
create policy quotes_insert_own on public.quotes for insert to authenticated
  with check (user_id = auth.uid());
create policy quotes_update_own on public.quotes for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy quotes_delete_own on public.quotes for delete to authenticated
  using (user_id = auth.uid());

grant select, insert, update, delete on public.quotes to authenticated;
grant all on public.quotes to service_role;

-- ---------------------------------------------------------------------------
-- Reading quotes
-- ---------------------------------------------------------------------------

/**
 * The Quotes section of a book page: the reader's own quotes from this book, then those of
 * friends and clubmates (any edition), in book order. `covered` marks quotes the apps hide
 * behind "Tap to reveal" because the person looking hasn't started the book. Quotes further
 * on than they have read are left out and only counted.
 *
 * { viewer: 'reading' | 'not_started', quotes: [...], locked_count, next_locked_percent }
 */
create function public.book_quotes(p_book uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with target as (
    select app.book_key(p_book) as k
  ),
  pos as (
    select (select p.pos from app.my_book_positions() p where p.k = (select k from target)) as pos
  ),
  -- The reader, and the friends and clubmates whose shelves they can see.
  people as (
    select auth.uid() as id
    union
    select v.id from app.visible_readers() v(id)
    where app.are_friends(auth.uid(), v.id) or app.shares_club(auth.uid(), v.id)
  ),
  theirs as (
    select q.* from public.quotes q
    where auth.uid() is not null
      and q.user_id in (select id from people)
      and (q.user_id = auth.uid() or q.visibility = 'shelf')
  ),
  -- Which of the books they quoted are this book (any edition): one key per book, not per quote.
  editions as (
    select d.book_id from (select distinct t.book_id from theirs t) d
    where d.book_id = p_book or app.book_key(d.book_id) = (select k from target)
  ),
  found as (
    select t.*, t.user_id = auth.uid() as mine
    from theirs t
    where t.book_id in (select book_id from editions)
  ),
  shown as (
    select f.* from found f, pos where f.mine or f.percent <= coalesce(pos.pos, 100)
  ),
  locked as (
    select f.percent from found f, pos where not f.mine and f.percent > coalesce(pos.pos, 100)
  )
  select jsonb_build_object(
    'viewer', case when (select pos from pos) is null then 'not_started' else 'reading' end,
    'locked_count', (select count(*) from locked),
    'next_locked_percent', (select min(percent) from locked),
    'quotes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id,
        'user_id', o.user_id,
        'username', p.username,
        'display_name', p.display_name,
        'avatar_url', p.avatar_url,
        'book_id', o.book_id,
        'body', o.body,
        'note', o.note,
        'percent', o.percent,
        'place_label', o.place_label,
        'visibility', o.visibility,
        'pinned', o.pinned_at is not null,
        'source', o.source,
        'created_at', o.created_at,
        'mine', o.mine,
        'covered', not o.mine and (select pos from pos) is null
      ) order by o.mine desc, o.percent nulls last, o.created_at)
      from (select * from shown order by mine desc, percent nulls last, created_at limit 200) o
      join public.profiles p on p.id = o.user_id
    ), '[]'::jsonb)
  );
$$;

/**
 * The Quotes row of a profile: that reader's quotes the person looking may see, pinned
 * favourites first, then newest, each with its book. `covered` as in book_quotes, worked
 * out per book. Quotes locked by the spoiler rule are left out and only counted.
 *
 * { quotes: [...], total, locked_count }
 */
create function public.reader_quotes(p_user uuid, p_limit int default 30)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with theirs as (
    select q.*, q.user_id = auth.uid() as mine
    from public.quotes q
    where auth.uid() is not null
      and q.user_id = p_user
      and (
        q.user_id = auth.uid()
        or (q.visibility = 'shelf' and q.user_id in (select app.visible_readers()))
      )
  ),
  -- Where the person looking is in each of those books: one lookup per book, not per quote.
  places as (
    select d.book_id, (select p.pos from app.my_book_positions() p where p.k = app.book_key(d.book_id)) as pos
    from (select distinct t.book_id from theirs t) d
  ),
  found as (
    select t.*, pl.pos from theirs t join places pl on pl.book_id = t.book_id
  ),
  shown as (
    select f.* from found f where f.mine or f.percent <= coalesce(f.pos, 100)
  )
  select jsonb_build_object(
    'total', (select count(*) from shown),
    'locked_count', (select count(*) from found f where not f.mine and f.percent > coalesce(f.pos, 100)),
    'quotes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id,
        'user_id', o.user_id,
        'book_id', o.book_id,
        'book_title', b.title,
        'book_authors', b.authors,
        'book_cover_url', coalesce(ub.cover_url, b.cover_url),
        'body', o.body,
        'note', o.note,
        'percent', o.percent,
        'place_label', o.place_label,
        'visibility', o.visibility,
        'pinned', o.pinned_at is not null,
        'source', o.source,
        'created_at', o.created_at,
        'mine', o.mine,
        'covered', not o.mine and o.pos is null
      ) order by o.pinned_at desc nulls last, o.created_at desc)
      from (
        select * from shown order by pinned_at desc nulls last, created_at desc
        limit greatest(1, least(p_limit, 200))
      ) o
      join public.books b on b.id = o.book_id
      left join public.user_books ub on ub.user_id = o.user_id and ub.book_id = o.book_id
    ), '[]'::jsonb)
  );
$$;

revoke execute on function public.book_quotes(uuid) from public, anon;
grant execute on function public.book_quotes(uuid) to authenticated;
revoke execute on function public.reader_quotes(uuid, int) from public, anon;
grant execute on function public.reader_quotes(uuid, int) to authenticated;

-- ---------------------------------------------------------------------------
-- Reports: a quote goes to the operators (it belongs to no club)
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
      when 'user' then concat_ws(' · ', t.display_name, '@' || t.username, t.bio)
      when 'quote' then concat_ws(' · ', qt.body, qt.note)
    end,
    case r.subject_type::text
      when 'comment' then c.id is null or c.deleted_at is not null
      when 'meeting' then m.id is null
      when 'club' then cl.id is null
      when 'user' then t.id is null
      when 'quote' then qt.id is null
    end
  from public.reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.clubs rc on rc.id = r.club_id
  left join public.comments c on r.subject_type::text = 'comment' and c.id = r.subject_id
  left join public.meetings m on r.subject_type::text = 'meeting' and m.id = r.subject_id
  left join public.clubs cl on r.subject_type::text = 'club' and cl.id = r.subject_id
  left join public.quotes qt on r.subject_type::text = 'quote' and qt.id = r.subject_id
  left join public.profiles t on t.id = case r.subject_type::text
    when 'user' then r.subject_id
    when 'comment' then c.author_id
    when 'meeting' then m.created_by
    when 'club' then cl.created_by
    when 'quote' then qt.user_id
  end
  order by (r.status = 'open') desc, r.created_at desc
  limit greatest(1, least(p_limit, 500));
end;
$$;

/**
 * Close a report. As before (dismiss / handled / suspended / remove), and `remove` now
 * also takes down a reported quote.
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
