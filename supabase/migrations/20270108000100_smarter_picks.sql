-- Smarter recommendations, round three.
--
-- * discovery_dismissals.reason/genres/pages: "Not for me" can say why ("Not my kind of
--   book", "Too long", "Not this author"), so Discover learns from it.
-- * reader_picks: each reader's weekly "Picked for you" list, written only by the server.
-- * picks_usage + claim_reader_picks(): the spending guard for those picks. Every call to
--   Claude must first win a claim here, which allows at most one try per reader per day,
--   a fresh list at most weekly (sooner only after they finish a book), and hard caps of
--   50 calls a day and 400 a month across everyone. Only the server's secret key can claim.

alter table public.discovery_dismissals
  add column reason text,
  add column genres text[] not null default '{}',
  add column pages int,
  add constraint discovery_dismissals_reason check (reason is null or reason in ('genre', 'length', 'author')),
  add constraint discovery_dismissals_genres check (cardinality(genres) <= 6 and genres <@ app.genre_slugs()),
  add constraint discovery_dismissals_pages check (pages is null or pages between 1 and 20000);

create table public.reader_picks (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  -- [{ "title", "authors", "why", "openLibraryId", "coverUrl", "pageCount", "isbn13", "genres", "rating" }]
  picks jsonb not null default '[]',
  -- How many books on the reader's shelf the list was based on.
  basis int not null default 0,
  made_at timestamptz,
  tried_at timestamptz,
  constraint reader_picks_picks check (
    jsonb_typeof(picks) = 'array' and jsonb_array_length(picks) <= 14 and octet_length(picks::text) <= 40000
  )
);

alter table public.reader_picks enable row level security;
create policy reader_picks_select_own on public.reader_picks for select to authenticated using (user_id = auth.uid());
revoke all on public.reader_picks from anon, authenticated;
grant select on public.reader_picks to authenticated;
grant all on public.reader_picks to service_role;

create table public.picks_usage (
  day date primary key,
  calls int not null default 0
);

alter table public.picks_usage enable row level security;
revoke all on public.picks_usage from anon, authenticated;
grant all on public.picks_usage to service_role;

create function public.claim_reader_picks(p_user uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.reader_picks;
begin
  insert into public.reader_picks (user_id) values (p_user) on conflict (user_id) do nothing;
  select * into r from public.reader_picks where user_id = p_user for update;

  -- One try a day per reader, whether or not it worked.
  if r.tried_at is not null and r.tried_at > now() - interval '1 day' then
    return false;
  end if;
  -- A fresh list weekly, or sooner once they've finished another book.
  if r.made_at is not null and r.made_at > now() - interval '7 days' and not exists (
    select 1 from public.user_books ub
    where ub.user_id = p_user and ub.status = 'finished' and ub.updated_at > r.made_at
  ) then
    return false;
  end if;

  -- Hard caps for everyone together: 400 calls a month, 50 a day.
  perform pg_advisory_xact_lock(hashtext('public.picks_usage'));
  if (select coalesce(sum(calls), 0) from public.picks_usage
      where day >= date_trunc('month', current_date)::date) >= 400 then
    return false;
  end if;
  insert into public.picks_usage as u (day, calls) values (current_date, 1)
    on conflict (day) do update set calls = u.calls + 1 where u.calls < 50;
  if not found then
    return false;
  end if;

  update public.reader_picks set tried_at = now() where user_id = p_user;
  return true;
end;
$$;

revoke execute on function public.claim_reader_picks(uuid) from public, anon, authenticated;
grant execute on function public.claim_reader_picks(uuid) to service_role;
