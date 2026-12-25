-- Comment and react while reading.
--
-- 1. passages: one spot in a club's book that somebody commented on or reacted to: words they
--    picked, a page or two, a chapter, or a stretch of the audiobook. It keeps those words
--    (1,000 characters at most), a label and where it starts and ends, as percents.
-- 2. comments.passage_id: a comment about a passage is still an ordinary comment, so replies,
--    edits, hiding, reports, notifications and "New" work as they did. It can't be anchored
--    before its passage ends.
-- 3. passage_reactions: an emoji on a passage, from a fixed list.
-- 4. Everything is read and written through four functions, which hold the spoiler rule: other
--    people's comments and reactions show once you are at or past them. The reader knows more
--    than the logged place (it only saves every point or so), so it may say how far the page on
--    screen goes; that counts for at most 5 points past the logged place.
--
-- passages has no book_id: it follows its club_books row, so app.join_books() needs no line.

create table public.passages (
  id uuid primary key default gen_random_uuid(),
  club_book_id uuid not null references public.club_books (id) on delete cascade,
  created_by uuid references public.profiles (id) on delete set null,
  kind text not null,
  quote text,
  label text,
  from_percent numeric(5, 2) not null,
  -- Where it ends: nobody sees anything on it before they have read this far.
  anchor_percent numeric(5, 2) not null,
  -- The words without spaces, case or punctuation, so two copies' quote marks don't matter.
  quote_key text,
  created_at timestamptz not null default now(),
  constraint passages_kind check (kind in ('text', 'pages', 'chapter', 'audio')),
  constraint passages_quote check ((kind = 'text') = (quote is not null) and char_length(quote) between 1 and 1000),
  constraint passages_quote_key check ((quote is null) = (quote_key is null)),
  constraint passages_label check (char_length(label) between 1 and 200),
  constraint passages_range check (from_percent >= 0 and from_percent <= anchor_percent and anchor_percent <= 100)
);

create index passages_club_book_idx on public.passages (club_book_id, anchor_percent);
create index passages_created_by_idx on public.passages (created_by);

create table public.passage_reactions (
  passage_id uuid not null references public.passages (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null,
  created_at timestamptz not null default now(),
  primary key (passage_id, user_id, kind),
  -- The list in src/domain/passages.ts (PASSAGE_REACTIONS), mirrored in the iPhone app.
  constraint passage_reactions_kind check (kind in (
    'love', 'laugh', 'wow', 'sad', 'fire', 'hmm',
    'cry', 'angry', 'scared', 'clap', 'heart_eyes', 'skull', 'eyes', 'broken', 'party', 'sparkle', 'agree'
  ))
);

create index passage_reactions_user_idx on public.passage_reactions (user_id);

-- Cascade, not set null: a passage only ever goes with its club's book, which takes the
-- comments too, and clearing the column would count as moving the comment.
alter table public.comments add column passage_id uuid references public.passages (id) on delete cascade;
create index comments_passage_idx on public.comments (passage_id) where passage_id is not null;

alter table public.passages enable row level security;
alter table public.passage_reactions enable row level security;

-- Directly, only what is yours (your data download reads it this way).
create policy passages_select_own on public.passages for select to authenticated
  using (created_by = (select auth.uid()));
create policy passage_reactions_select_own on public.passage_reactions for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.passages, public.passage_reactions from anon, authenticated;
grant select on public.passages, public.passage_reactions to authenticated;
grant all on public.passages, public.passage_reactions to service_role;

-- ---------------------------------------------------------------------------
-- Comments know their passage
-- ---------------------------------------------------------------------------

create or replace function app.comments_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent public.comments%rowtype;
  v_passage public.passages%rowtype;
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
    -- A reply is never less spoilery than what it replies to, and is about the same passage.
    new.anchor_percent := greatest(new.anchor_percent, v_parent.anchor_percent);
    new.passage_id := v_parent.passage_id;
  end if;

  if new.passage_id is not null then
    select * into v_passage from public.passages where id = new.passage_id;
    if not found or v_passage.club_book_id <> new.club_book_id then
      raise exception 'passage must be in the same discussion' using errcode = '23503';
    end if;
    new.anchor_percent := greatest(new.anchor_percent, v_passage.anchor_percent);
  end if;

  new.author_id := auth.uid();
  new.edited_at := null;
  new.deleted_at := null;
  new.hidden_at := null;
  new.hidden_by := null;
  return new;
end;
$$;

-- As in 20270125000200_club_powers.sql, and a comment can't change passage either.
create or replace function app.comments_guard_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  -- A deleted account leaves author_id null: nobody is its author any more.
  v_is_author boolean := coalesce(old.author_id = auth.uid(), false);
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

  if (new.club_book_id, new.club_id, new.book_id, new.author_id, new.parent_id, new.passage_id, new.created_at)
     is distinct from (old.club_book_id, old.club_id, old.book_id, old.author_id, old.parent_id, old.passage_id, old.created_at) then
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

-- ---------------------------------------------------------------------------
-- Who sees what
-- ---------------------------------------------------------------------------

/** How far the caller has got: their logged place, or the page on screen up to 5 points past it. */
create function app.passage_limit(p_book uuid, p_reached numeric)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(v.pos, least(coalesce(p_reached, 0), v.pos + 5))
  from (select app.viewer_position(p_book) as pos) v;
$$;

/** The comments on a passage the caller may read: comments_select, with the limit above. */
create function app.passage_comments(p_passage uuid, p_limit numeric)
returns setof public.comments
language sql
stable
security definer
set search_path = ''
as $$
  select c.* from public.comments c
  where c.passage_id = p_passage
    and app.is_club_member(c.club_id)
    and (
      c.author_id = auth.uid()
      or (
        c.anchor_percent <= p_limit
        and not app.hidden_by_block(c.author_id, c.club_id)
        and (c.hidden_at is null or app.is_club_admin(c.club_id))
      )
    );
$$;

/** A passage as both apps read it, or null when nothing on it is the caller's to see. */
create function app.passage_json(p public.passages, p_club uuid, p_limit numeric)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when c.rows > 0 or r.tally <> '[]'::jsonb then jsonb_build_object(
    'id', p.id,
    'kind', p.kind,
    'quote', p.quote,
    'label', p.label,
    'from_percent', p.from_percent,
    'anchor_percent', p.anchor_percent,
    'created_at', p.created_at,
    'comment_count', c.live,
    'reactions', r.tally
  ) end
  from (
    select count(*) as rows, count(*) filter (where pc.deleted_at is null and pc.hidden_at is null) as live
    from app.passage_comments(p.id, p_limit) pc
  ) c
  cross join (
    select coalesce(jsonb_agg(jsonb_build_object('kind', k.kind, 'count', k.n, 'mine', k.mine) order by k.first_at, k.kind), '[]'::jsonb) as tally
    from (
      select pr.kind, count(*) as n, bool_or(pr.user_id = auth.uid()) as mine, min(pr.created_at) as first_at
      from public.passage_reactions pr
      where pr.passage_id = p.id
        and (pr.user_id = auth.uid() or (p.anchor_percent <= p_limit and not app.hidden_by_block(pr.user_id, p_club)))
      group by pr.kind
    ) k
  ) r;
$$;

/**
 * Every passage of a club's book the caller has reached (or marked themselves), in book order,
 * and where the next one they haven't reached is, so the reader knows when to ask again.
 */
create function public.club_passages(p_club_book uuid, p_reached numeric default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_club uuid;
  v_book uuid;
  v_limit numeric;
begin
  select cb.club_id, cb.book_id into v_club, v_book from public.club_books cb where cb.id = p_club_book;
  if v_club is null or not app.is_club_member(v_club) then
    return jsonb_build_object('passages', '[]'::jsonb, 'next', null);
  end if;
  v_limit := app.passage_limit(v_book, p_reached);
  return jsonb_build_object(
    'passages', (
      select coalesce(jsonb_agg(x.j order by x.anchor_percent, x.created_at), '[]'::jsonb)
      from (
        select app.passage_json(p, v_club, v_limit) as j, p.anchor_percent, p.created_at
        from public.passages p where p.club_book_id = p_club_book
      ) x
      where x.j is not null
    ),
    'next', least(
      (
        select min(c.anchor_percent) from public.comments c
        where c.club_book_id = p_club_book and c.passage_id is not null and c.anchor_percent > v_limit
          and c.author_id is distinct from auth.uid() and c.deleted_at is null and c.hidden_at is null
          and not coalesce(app.hidden_by_block(c.author_id, v_club), false)
      ),
      (
        select min(p.anchor_percent)
        from public.passages p join public.passage_reactions pr on pr.passage_id = p.id
        where p.club_book_id = p_club_book and p.anchor_percent > v_limit
          and pr.user_id <> auth.uid() and not app.hidden_by_block(pr.user_id, v_club)
      )
    )
  );
end;
$$;

/** One passage and its comments, shaped as COMMENT_COLUMNS (src/lib/reads.ts). Null when there is nothing to see. */
create function public.passage_thread(p_passage uuid, p_reached numeric default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  p public.passages;
  v_club uuid;
  v_book uuid;
  v_limit numeric;
  v_passage jsonb;
begin
  select * into p from public.passages where id = p_passage;
  select cb.club_id, cb.book_id into v_club, v_book from public.club_books cb where cb.id = p.club_book_id;
  if v_club is null or not app.is_club_member(v_club) then
    return null;
  end if;
  v_limit := app.passage_limit(v_book, p_reached);
  v_passage := app.passage_json(p, v_club, v_limit);
  if v_passage is null then
    return null;
  end if;
  return jsonb_build_object(
    'passage', v_passage,
    'comments', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', c.id,
        'parent_id', c.parent_id,
        'passage_id', c.passage_id,
        'author_id', c.author_id,
        'body', c.body,
        'anchor_percent', c.anchor_percent,
        'anchor_label', c.anchor_label,
        'created_at', c.created_at,
        'edited_at', c.edited_at,
        'deleted_at', c.deleted_at,
        'hidden_at', c.hidden_at,
        'author', (
          select jsonb_build_object('display_name', a.display_name, 'username', a.username, 'avatar_url', a.avatar_url)
          from public.profiles a where a.id = c.author_id
        ),
        'reactions', (
          select coalesce(jsonb_agg(jsonb_build_object('kind', cr.kind, 'user_id', cr.user_id)), '[]'::jsonb)
          from public.comment_reactions cr
          where cr.comment_id = c.id and not app.is_blocked_pair(auth.uid(), cr.user_id)
        )
      ) order by c.created_at), '[]'::jsonb)
      from app.passage_comments(p.id, v_limit) c
    )
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Marking a passage
-- ---------------------------------------------------------------------------

create function app.quote_key(p_quote text)
returns text
language sql
immutable
set search_path = ''
as $$
  select md5(nullif(regexp_replace(lower(p_quote), '[[:space:][:punct:]“”‘’«»—–…]+', '', 'g'), ''));
$$;

create function app.add_passage_reaction(p_passage uuid, p_club_book uuid, p_kind text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (
    select count(*) from public.passage_reactions pr join public.passages p on p.id = pr.passage_id
    where pr.user_id = auth.uid() and p.club_book_id = p_club_book
  ) >= 2000 then
    raise exception 'that is a lot of reactions on one book' using errcode = '54000';
  end if;
  insert into public.passage_reactions (passage_id, user_id, kind) values (p_passage, auth.uid(), p_kind)
  on conflict do nothing;
end;
$$;

/**
 * React to, or comment on, a spot in a club's book. The same words within 3 points of each
 * other (editions differ) are one passage, and so is the same page, chapter or audio stretch.
 */
create function public.mark_passage(
  p_club_book uuid,
  p_kind text,
  p_quote text,
  p_from numeric,
  p_to numeric,
  p_label text,
  p_reaction text default null,
  p_comment text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_club uuid;
  v_id uuid;
  v_quote text := nullif(btrim(p_quote), '');
  v_key text;
  v_label text := nullif(left(btrim(p_label), 200), '');
  -- Outward, so rounding never opens it early.
  v_to numeric := ceil(p_to * 100) / 100;
  v_from numeric := least(floor(p_from * 100) / 100, v_to);
  v_near numeric := case p_kind when 'text' then 3 when 'chapter' then 1 else 0.1 end;
begin
  select cb.club_id into v_club from public.club_books cb where cb.id = p_club_book;
  if auth.uid() is null or v_club is null or not app.is_club_member(v_club) then
    raise exception 'only members can comment here' using errcode = '42501';
  end if;
  if p_reaction is null and nullif(btrim(p_comment), '') is null then
    raise exception 'pick a reaction or write a comment' using errcode = '22023';
  end if;
  if p_kind = 'text' then
    v_key := app.quote_key(v_quote);
    if v_key is null then
      raise exception 'pick some words first' using errcode = '22023';
    end if;
  else
    v_quote := null;
  end if;

  -- Two people marking the same words at once make one passage.
  perform pg_advisory_xact_lock(hashtextextended('passage:' || p_club_book::text, 0));
  select p.id into v_id
  from public.passages p
  where p.club_book_id = p_club_book and p.kind = p_kind
    and p.quote_key is not distinct from v_key
    and abs(p.anchor_percent - v_to) <= v_near
    and (v_key is not null or abs(p.from_percent - v_from) <= v_near)
  order by abs(p.anchor_percent - v_to), p.created_at
  limit 1;
  if v_id is null then
    insert into public.passages (club_book_id, created_by, kind, quote, quote_key, label, from_percent, anchor_percent)
    values (p_club_book, auth.uid(), p_kind, v_quote, v_key, v_label, v_from, v_to)
    returning id into v_id;
  end if;

  if p_reaction is not null then
    perform app.add_passage_reaction(v_id, p_club_book, p_reaction);
  end if;
  if nullif(btrim(p_comment), '') is not null then
    insert into public.comments (club_book_id, passage_id, body, anchor_percent, anchor_label)
    values (p_club_book, v_id, btrim(p_comment), v_to, v_label);
  end if;
  return v_id;
end;
$$;

/** Add or take back your reaction on a passage you can see. */
create function public.set_passage_reaction(p_passage uuid, p_kind text, p_on boolean, p_reached numeric default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.passages;
  v_club uuid;
  v_book uuid;
begin
  if not p_on then
    delete from public.passage_reactions where passage_id = p_passage and user_id = auth.uid() and kind = p_kind;
    return;
  end if;
  select * into p from public.passages where id = p_passage;
  select cb.club_id, cb.book_id into v_club, v_book from public.club_books cb where cb.id = p.club_book_id;
  if v_club is null or not app.is_club_member(v_club)
     or app.passage_json(p, v_club, app.passage_limit(v_book, p_reached)) is null then
    raise exception 'you can''t react to that' using errcode = '42501';
  end if;
  perform app.add_passage_reaction(p.id, p.club_book_id, p_kind);
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'app.passage_limit(uuid, numeric)',
    'app.passage_comments(uuid, numeric)',
    'app.passage_json(public.passages, uuid, numeric)',
    'app.quote_key(text)',
    'app.add_passage_reaction(uuid, uuid, text)'
  ] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array[
    'public.club_passages(uuid, numeric)',
    'public.passage_thread(uuid, numeric)',
    'public.mark_passage(uuid, text, text, numeric, numeric, text, text, text)',
    'public.set_passage_reaction(uuid, text, boolean, numeric)'
  ] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;
