-- Club activity ported from the old app: book selection rounds with ranked (Borda) voting,
-- and quick polls.
--
-- Round flow: nominating -> voting -> closed. Members nominate books, then rank the
-- nominations. Closing tallies Borda points in the database and adds the winner to the
-- club's books, so every client gets the same result and nobody can stuff a ballot.
-- Ballots are private: you see your own, and only totals once the round is closed.

create type public.round_status as enum ('nominating', 'voting', 'closed');

create table public.book_rounds (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  title text not null,
  status public.round_status not null default 'nominating',
  nominations_per_member smallint not null default 2,
  winner_book_id uuid references public.books (id) on delete set null,
  created_by uuid references public.profiles (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  constraint book_rounds_title_length check (char_length(trim(title)) between 1 and 120),
  constraint book_rounds_nominations check (nominations_per_member between 1 and 10)
);

create index book_rounds_club_idx on public.book_rounds (club_id, created_at desc);
-- One open round per club at a time keeps the flow simple for members.
create unique index book_rounds_one_open on public.book_rounds (club_id) where status <> 'closed';

create table public.round_nominations (
  id uuid primary key default gen_random_uuid(),
  round_id uuid not null references public.book_rounds (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  nominated_by uuid references public.profiles (id) on delete set null default auth.uid(),
  pitch text,
  created_at timestamptz not null default now(),
  constraint round_nominations_unique unique (round_id, book_id),
  constraint round_nominations_pitch_length check (pitch is null or char_length(pitch) <= 500)
);

create table public.round_ballots (
  round_id uuid not null references public.book_rounds (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  -- Nomination ids, most preferred first. Unranked nominations score 0.
  ranking uuid[] not null,
  updated_at timestamptz not null default now(),
  primary key (round_id, user_id),
  constraint round_ballots_ranking_size check (cardinality(ranking) between 1 and 50)
);

create function app.round_club(p_round uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select club_id from public.book_rounds where id = p_round;
$$;

create function app.round_status_of(p_round uuid)
returns public.round_status
language sql
stable
security definer
set search_path = ''
as $$
  select status from public.book_rounds where id = p_round;
$$;

-- Nominations: only while nominating, within the per-member limit.
create function app.round_nominations_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round public.book_rounds%rowtype;
  v_count int;
begin
  select * into v_round from public.book_rounds where id = new.round_id;
  if v_round.status <> 'nominating' then
    raise exception 'nominations are closed' using errcode = '42501';
  end if;
  new.nominated_by := auth.uid();
  select count(*) into v_count
  from public.round_nominations
  where round_id = new.round_id and nominated_by = auth.uid();
  if v_count >= v_round.nominations_per_member then
    raise exception 'you have used all your nominations' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger round_nominations_check before insert on public.round_nominations
  for each row execute function app.round_nominations_check();

-- Ballots: only while voting, and only ranking this round's nominations, each once.
create function app.round_ballots_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if app.round_status_of(new.round_id) is distinct from 'voting' then
    raise exception 'voting is not open' using errcode = '42501';
  end if;
  if (select count(distinct x) from unnest(new.ranking) x) <> cardinality(new.ranking) then
    raise exception 'each book can be ranked once' using errcode = '22023';
  end if;
  if exists (
    select 1 from unnest(new.ranking) x
    where not exists (select 1 from public.round_nominations n where n.id = x and n.round_id = new.round_id)
  ) then
    raise exception 'ballot ranks a book that is not nominated' using errcode = '22023';
  end if;
  new.user_id := auth.uid();
  new.updated_at := now();
  return new;
end;
$$;

create trigger round_ballots_check before insert or update on public.round_ballots
  for each row execute function app.round_ballots_check();

-- Borda count: with N nominations, a book ranked k-th (1-based) gets N - k + 1 points.
-- Ties break on first-place votes, then on who nominated first.
create function public.round_results(p_round uuid)
returns table (nomination_id uuid, book_id uuid, points bigint, first_place bigint, ballots bigint)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_club uuid := app.round_club(p_round);
begin
  if v_club is null or not app.is_club_member(v_club) then
    return;
  end if;
  -- Totals stay secret until the round closes, so early results can't sway votes.
  if app.round_status_of(p_round) <> 'closed' then
    return;
  end if;
  return query
    with n as (
      select id, book_id, created_at, (select count(*) from public.round_nominations x where x.round_id = p_round) as total
      from public.round_nominations where round_id = p_round
    ),
    scored as (
      select r.nom, (n.total - r.pos + 1) as pts, (r.pos = 1) as first
      from public.round_ballots b
      cross join lateral unnest(b.ranking) with ordinality as r(nom, pos)
      join n on n.id = r.nom
      where b.round_id = p_round
    )
    select n.id, n.book_id,
      coalesce(sum(s.pts), 0)::bigint,
      count(*) filter (where s.first)::bigint,
      (select count(*) from public.round_ballots b where b.round_id = p_round)::bigint
    from n
    left join scored s on s.nom = n.id
    group by n.id, n.book_id, n.created_at
    order by 3 desc, 4 desc, n.created_at;
end;
$$;

-- Admins move a round along. Closing tallies the votes and puts the winner up next
-- (or reading now, when the club has no current book).
create function public.advance_round(p_round uuid)
returns public.round_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round public.book_rounds%rowtype;
  v_winner uuid;
begin
  select * into v_round from public.book_rounds where id = p_round for update;
  if not found or not app.is_club_admin(v_round.club_id) then
    raise exception 'only club admins can run a round' using errcode = '42501';
  end if;

  if v_round.status = 'nominating' then
    if not exists (select 1 from public.round_nominations where round_id = p_round) then
      raise exception 'nominate at least one book first' using errcode = '22023';
    end if;
    update public.book_rounds set status = 'voting' where id = p_round;
    return 'voting';
  elsif v_round.status = 'voting' then
    update public.book_rounds set status = 'closed', closed_at = now() where id = p_round;
    select r.book_id into v_winner from public.round_results(p_round) r limit 1;
    update public.book_rounds set winner_book_id = v_winner where id = p_round;
    if v_winner is not null then
      insert into public.club_books (club_id, book_id, status, added_by)
      values (
        v_round.club_id, v_winner,
        case when exists (select 1 from public.club_books where club_id = v_round.club_id and status = 'current')
          then 'upcoming'::public.club_book_status else 'current'::public.club_book_status end,
        auth.uid()
      )
      on conflict (club_id, book_id) do nothing;
    end if;
    return 'closed';
  end if;
  return v_round.status;
end;
$$;

-- ---------------------------------------------------------------------------
-- Polls: a question with 2-10 options, single or multiple choice.
-- ---------------------------------------------------------------------------

create table public.polls (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  question text not null,
  allow_multiple boolean not null default false,
  closes_at timestamptz,
  closed_at timestamptz,
  created_by uuid references public.profiles (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  constraint polls_question_length check (char_length(trim(question)) between 1 and 300)
);

create index polls_club_idx on public.polls (club_id, created_at desc);

create table public.poll_options (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public.polls (id) on delete cascade,
  label text not null,
  position smallint not null,
  constraint poll_options_label_length check (char_length(trim(label)) between 1 and 120),
  constraint poll_options_position unique (poll_id, position)
);

create table public.poll_votes (
  poll_id uuid not null references public.polls (id) on delete cascade,
  option_id uuid not null references public.poll_options (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  created_at timestamptz not null default now(),
  primary key (option_id, user_id)
);

create index poll_votes_poll_idx on public.poll_votes (poll_id);

create function app.poll_club(p_poll uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select club_id from public.polls where id = p_poll;
$$;

create function app.poll_is_open(p_poll uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.polls
    where id = p_poll and closed_at is null and (closes_at is null or closes_at > now())
  );
$$;

-- Create a poll with its options in one call.
create function public.create_poll(
  p_club uuid,
  p_question text,
  p_options text[],
  p_allow_multiple boolean default false,
  p_closes_at timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_options text[];
begin
  if not app.is_club_member(p_club) then
    raise exception 'not a member of that club' using errcode = '42501';
  end if;
  select array_agg(trim(o) order by ord) into v_options
  from unnest(p_options) with ordinality as t(o, ord)
  where char_length(trim(o)) > 0;
  if coalesce(cardinality(v_options), 0) not between 2 and 10 then
    raise exception 'a poll needs 2 to 10 options' using errcode = '22023';
  end if;

  insert into public.polls (club_id, question, allow_multiple, closes_at, created_by)
  values (p_club, trim(p_question), coalesce(p_allow_multiple, false), p_closes_at, auth.uid())
  returning id into v_id;
  insert into public.poll_options (poll_id, label, position)
  select v_id, o, (ord - 1)::smallint from unnest(v_options) with ordinality as t(o, ord);
  return v_id;
end;
$$;

-- Votes: open polls only; single-choice polls replace your previous choice.
create function app.poll_votes_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_multiple boolean;
begin
  select p.allow_multiple, o.poll_id into v_multiple, new.poll_id
  from public.poll_options o join public.polls p on p.id = o.poll_id
  where o.id = new.option_id;
  if new.poll_id is null then
    raise exception 'unknown option' using errcode = '23503';
  end if;
  if not app.poll_is_open(new.poll_id) then
    raise exception 'this poll is closed' using errcode = '42501';
  end if;
  new.user_id := auth.uid();
  if not v_multiple then
    delete from public.poll_votes where poll_id = new.poll_id and user_id = new.user_id;
  end if;
  return new;
end;
$$;

create trigger poll_votes_check before insert on public.poll_votes
  for each row execute function app.poll_votes_check();

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.book_rounds enable row level security;
alter table public.round_nominations enable row level security;
alter table public.round_ballots enable row level security;
alter table public.polls enable row level security;
alter table public.poll_options enable row level security;
alter table public.poll_votes enable row level security;

create policy rounds_select on public.book_rounds for select to authenticated
  using (app.is_club_member(club_id));
create policy rounds_insert_admin on public.book_rounds for insert to authenticated
  with check (app.is_club_admin(club_id) and created_by = auth.uid() and status = 'nominating');
create policy rounds_update_admin on public.book_rounds for update to authenticated
  using (app.is_club_admin(club_id)) with check (app.is_club_admin(club_id));
create policy rounds_delete_admin on public.book_rounds for delete to authenticated
  using (app.is_club_admin(club_id));

create policy nominations_select on public.round_nominations for select to authenticated
  using (app.is_club_member(app.round_club(round_id)));
create policy nominations_insert_member on public.round_nominations for insert to authenticated
  with check (app.is_club_member(app.round_club(round_id)) and nominated_by = auth.uid());
-- Withdraw your own nomination while nominating; admins can remove any.
create policy nominations_delete on public.round_nominations for delete to authenticated
  using (
    (nominated_by = auth.uid() and app.round_status_of(round_id) = 'nominating')
    or app.is_club_admin(app.round_club(round_id))
  );

create policy ballots_select_own on public.round_ballots for select to authenticated
  using (user_id = auth.uid());
create policy ballots_insert_own on public.round_ballots for insert to authenticated
  with check (user_id = auth.uid() and app.is_club_member(app.round_club(round_id)));
create policy ballots_update_own on public.round_ballots for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy ballots_delete_own on public.round_ballots for delete to authenticated
  using (user_id = auth.uid() and app.round_status_of(round_id) = 'voting');

create policy polls_select on public.polls for select to authenticated
  using (app.is_club_member(club_id));
-- Creation goes through create_poll(); creators and admins can close or delete.
create policy polls_update on public.polls for update to authenticated
  using (created_by = auth.uid() or app.is_club_admin(club_id))
  with check (created_by = auth.uid() or app.is_club_admin(club_id));
create policy polls_delete on public.polls for delete to authenticated
  using (created_by = auth.uid() or app.is_club_admin(club_id));

create policy poll_options_select on public.poll_options for select to authenticated
  using (app.is_club_member(app.poll_club(poll_id)));

-- Poll votes are visible to the club (like a show of hands).
create policy poll_votes_select on public.poll_votes for select to authenticated
  using (app.is_club_member(app.poll_club(poll_id)) and not app.is_blocked_pair(auth.uid(), user_id));
create policy poll_votes_insert_own on public.poll_votes for insert to authenticated
  with check (user_id = auth.uid() and app.is_club_member(app.poll_club(poll_id)));
create policy poll_votes_delete_own on public.poll_votes for delete to authenticated
  using (user_id = auth.uid() and app.poll_is_open(poll_id));

-- ---------------------------------------------------------------------------
-- Grants (Supabase no longer grants these automatically; see 20261208000700)
-- ---------------------------------------------------------------------------

grant select, insert, delete on public.book_rounds to authenticated;
grant update (title, nominations_per_member) on public.book_rounds to authenticated;
grant select, insert, delete on public.round_nominations to authenticated;
grant select, insert, update, delete on public.round_ballots to authenticated;
grant select, delete on public.polls to authenticated;
grant update (closed_at) on public.polls to authenticated;
grant select on public.poll_options to authenticated;
grant select, insert, delete on public.poll_votes to authenticated;
grant all on public.book_rounds, public.round_nominations, public.round_ballots,
  public.polls, public.poll_options, public.poll_votes to service_role;

revoke execute on function public.round_results(uuid) from public, anon;
revoke execute on function public.advance_round(uuid) from public, anon;
revoke execute on function public.create_poll(uuid, text, text[], boolean, timestamptz) from public, anon;
grant execute on function public.round_results(uuid) to authenticated;
grant execute on function public.advance_round(uuid) to authenticated;
grant execute on function public.create_poll(uuid, text, text[], boolean, timestamptz) to authenticated;
