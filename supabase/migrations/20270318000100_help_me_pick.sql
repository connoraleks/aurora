-- "Help me pick": a reader puts two to four books from their library up for a vote, and anyone
-- with the link says which one to read next, signed in or not.
--
-- The link is the only key: the code is random and nothing lists these votes. The tables are
-- closed to everyone but the reader who made the vote (their own rows, to read), and every
-- change goes through the functions below. What the link shows: the reader's display name,
-- the books with the covers they chose, and the count once you have voted or it is over.
-- A book marked private after the vote started is left off, with its votes.

create table public.pick_votes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- Short, and without letters that look alike: it is typed off a picture as often as tapped.
  code text not null unique check (code ~ '^[a-z2-9]{8}$'),
  closes_at timestamptz not null,
  created_at timestamptz not null default now(),
  check (closes_at >= created_at)
);
comment on table public.pick_votes is 'A reader asking friends which book to read next (help me pick).';
create index pick_votes_user_idx on public.pick_votes (user_id, created_at desc);

create table public.pick_vote_books (
  vote_id uuid not null references public.pick_votes (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  position smallint not null check (position between 1 and 4),
  primary key (vote_id, book_id),
  unique (vote_id, position)
);
create index pick_vote_books_book_idx on public.pick_vote_books (book_id);

create table public.pick_vote_ballots (
  vote_id uuid not null,
  -- Who voted, only to keep it to one each: the account's id when signed in, else a hash of a
  -- random id the browser keeps. Never shown to anyone, the reader included.
  voter text not null check (char_length(voter) between 16 and 64),
  book_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (vote_id, voter),
  foreign key (vote_id, book_id) references public.pick_vote_books (vote_id, book_id) on delete cascade
);
create index pick_vote_ballots_book_idx on public.pick_vote_ballots (vote_id, book_id);

alter table public.pick_votes enable row level security;
alter table public.pick_vote_books enable row level security;
alter table public.pick_vote_ballots enable row level security;

create policy "readers see their own votes" on public.pick_votes
  for select to authenticated using (user_id = (select auth.uid()));
create policy "readers see their own votes' books" on public.pick_vote_books
  for select to authenticated using (
    exists (select 1 from public.pick_votes v where v.id = vote_id and v.user_id = (select auth.uid()))
  );
-- No policy on the ballots: nobody reads them, only the counts below.

revoke all on public.pick_votes, public.pick_vote_books, public.pick_vote_ballots from anon, authenticated;
grant select on public.pick_votes, public.pick_vote_books to authenticated;

/** One vote as `p_voter` sees it. Checks nothing: callers decide who may ask. */
create function app.pick_vote_json(p_vote public.pick_votes, p_voter text, p_mine boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with shown as (
    select vb.book_id, vb.position,
      (select count(*)::int from public.pick_vote_ballots bl where bl.vote_id = vb.vote_id and bl.book_id = vb.book_id) as votes
    from public.pick_vote_books vb
    where vb.vote_id = p_vote.id and not app.keeps_private(p_vote.user_id, vb.book_id)
  ),
  voted as (
    select bl.book_id from public.pick_vote_ballots bl
    where bl.vote_id = p_vote.id and bl.voter = p_voter
      and exists (select 1 from shown s where s.book_id = bl.book_id)
  ),
  seen as (
    select (p_mine or p_vote.closes_at <= now() or exists (select 1 from voted)) as counts
  )
  select jsonb_build_object(
    'code', p_vote.code,
    'name', (select p.display_name from public.profiles p where p.id = p_vote.user_id),
    'closes_at', p_vote.closes_at,
    'closed', p_vote.closes_at <= now(),
    'mine', p_mine,
    'voted_for', (select v.book_id from voted v),
    'total', (select coalesce(sum(s.votes), 0)::int from shown s),
    'books', coalesce((
      select jsonb_agg(app.profile_book_json(p_vote.user_id, s.book_id)
        || jsonb_build_object('votes', case when (select counts from seen) then s.votes end) order by s.position)
      from shown s
    ), '[]'::jsonb)
  );
$$;
revoke execute on function app.pick_vote_json(public.pick_votes, text, boolean) from public, anon, authenticated;

/** Who is voting: the account when signed in, else the browser's id, hashed. Null: neither. */
create function app.pick_voter(p_browser text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when auth.uid() is not null then auth.uid()::text
    when char_length(p_browser) between 16 and 100 then encode(sha256(convert_to(p_browser, 'UTF8')), 'hex')
  end;
$$;
revoke execute on function app.pick_voter(text) from public, anon, authenticated;

/** Puts two to four of your books up for a vote. One at a time: close the last one first. */
create function public.start_pick_vote(p_books uuid[], p_hours int default 72)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_vote public.pick_votes;
  v_count int := (select count(distinct b) from unnest(p_books) b);
begin
  if v_me is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if v_count is distinct from cardinality(p_books) or v_count not between 2 and 4 then
    raise exception 'pick_vote_needs_two_to_four' using errcode = 'P0001';
  end if;
  if p_hours is null or p_hours not in (24, 72, 168) then
    raise exception 'pick_vote_bad_length' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from unnest(p_books) b
    where app.keeps_private(v_me, b)
      or not exists (select 1 from public.user_books ub where ub.user_id = v_me and ub.book_id = b)
  ) then
    raise exception 'pick_vote_not_your_book' using errcode = 'P0001';
  end if;
  -- Two taps at once wait here for each other, so only one vote can be open.
  perform pg_advisory_xact_lock(hashtextextended('pick_vote:' || v_me::text, 0));
  if exists (select 1 from public.pick_votes v where v.user_id = v_me and v.closes_at > now()) then
    raise exception 'pick_vote_already_open' using errcode = 'P0001';
  end if;
  if (select count(*) from public.pick_votes v where v.user_id = v_me and v.created_at > now() - interval '1 day') >= 10 then
    raise exception 'pick_vote_rate_limit' using errcode = 'P0001';
  end if;
  insert into public.pick_votes (user_id, code, closes_at)
  values (v_me, lower(app.random_code(8)), now() + make_interval(hours => p_hours))
  returning * into v_vote;
  insert into public.pick_vote_books (vote_id, book_id, position)
  select v_vote.id, b, n from unnest(p_books) with ordinality as t(b, n);
  return app.pick_vote_json(v_vote, null, true);
end;
$$;

/** Your latest vote, open or not, with its counts. Null when you never asked. */
create function public.my_pick_vote()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.pick_vote_json(v, null, true)
  from public.pick_votes v
  where v.user_id = auth.uid()
  order by v.created_at desc
  limit 1;
$$;

/** Ends your open vote now. Its link keeps showing how it went. */
create function public.close_pick_vote(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_vote public.pick_votes;
begin
  update public.pick_votes set closes_at = greatest(now(), created_at)
  where code = p_code and user_id = auth.uid() and closes_at > now();
  select * into v_vote from public.pick_votes where code = p_code and user_id = auth.uid();
  if v_vote.id is null then
    raise exception 'pick_vote_not_found' using errcode = 'P0002';
  end if;
  return app.pick_vote_json(v_vote, null, true);
end;
$$;

/** Takes a vote of yours away for good: its link stops working. */
create function public.delete_pick_vote(p_code text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.pick_votes where code = p_code and user_id = auth.uid();
$$;

/** A vote by its link's code. Null when there's none, or across a block. */
create function public.pick_vote(p_code text, p_browser text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_vote public.pick_votes;
begin
  select * into v_vote from public.pick_votes where code = lower(p_code);
  if v_vote.id is null or (v_me is not null and app.is_blocked_pair(v_me, v_vote.user_id)) then
    return null;
  end if;
  return app.pick_vote_json(v_vote, app.pick_voter(p_browser), v_me is not distinct from v_vote.user_id);
end;
$$;

/** Votes, or changes a vote, while it's open. The most ballots one vote takes is 1,000. */
create function public.cast_pick_vote(p_code text, p_book uuid, p_browser text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_voter text := app.pick_voter(p_browser);
  v_vote public.pick_votes;
begin
  -- Locked, so the count below holds when many vote at once.
  select * into v_vote from public.pick_votes where code = lower(p_code) for update;
  if v_vote.id is null or (v_me is not null and app.is_blocked_pair(v_me, v_vote.user_id)) then
    raise exception 'pick_vote_not_found' using errcode = 'P0002';
  end if;
  if v_me is not distinct from v_vote.user_id then
    raise exception 'pick_vote_is_yours' using errcode = 'P0001';
  end if;
  if v_vote.closes_at <= now() then
    raise exception 'pick_vote_closed' using errcode = 'P0001';
  end if;
  if v_voter is null then
    raise exception 'pick_vote_no_voter' using errcode = 'P0001';
  end if;
  if app.keeps_private(v_vote.user_id, p_book)
    or not exists (select 1 from public.pick_vote_books vb where vb.vote_id = v_vote.id and vb.book_id = p_book) then
    raise exception 'pick_vote_no_such_book' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.pick_vote_ballots bl where bl.vote_id = v_vote.id and bl.voter = v_voter)
    and (select count(*) from public.pick_vote_ballots bl where bl.vote_id = v_vote.id) >= 1000 then
    raise exception 'pick_vote_full' using errcode = 'P0001';
  end if;
  insert into public.pick_vote_ballots (vote_id, voter, book_id) values (v_vote.id, v_voter, p_book)
  on conflict (vote_id, voter) do update set book_id = excluded.book_id;
  return app.pick_vote_json(v_vote, v_voter, false);
end;
$$;

revoke execute on function
  public.start_pick_vote(uuid[], int), public.my_pick_vote(), public.close_pick_vote(text), public.delete_pick_vote(text),
  public.pick_vote(text, text), public.cast_pick_vote(text, uuid, text)
from public, anon;
grant execute on function public.start_pick_vote(uuid[], int), public.my_pick_vote(), public.close_pick_vote(text), public.delete_pick_vote(text) to authenticated;
grant execute on function public.pick_vote(text, text), public.cast_pick_vote(text, uuid, text) to anon, authenticated;
