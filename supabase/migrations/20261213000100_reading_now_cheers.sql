-- "Reading now" presence and cheers.
--
-- Presence: while the iPhone reader is open it calls set_reading_now(book) every couple of
-- minutes, and set_reading_now(null) when it closes. Friends and clubmates who can see your
-- shelf see a green ring on your photo while the heartbeat is fresh. Off with one setting.
--
-- Cheers: one-tap reactions (clap, fire, party) on a friend's progress, like a finish.

-- ---------------------------------------------------------------------------
-- Setting
-- ---------------------------------------------------------------------------

alter table public.user_settings
  add column show_reading_now boolean not null default true;

create function app.shows_reading_now(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select s.show_reading_now from public.user_settings s where s.user_id = p_user), true);
$$;

-- ---------------------------------------------------------------------------
-- Presence: one row per reader, kept fresh by the reader's heartbeat
-- ---------------------------------------------------------------------------

create table public.reading_presence (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  started_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.reading_presence enable row level security;

-- Visible to whoever may see your shelf, unless you turned "Show when I'm reading" off.
create policy reading_presence_select on public.reading_presence for select to authenticated
  using (
    user_id = auth.uid()
    or (app.can_see_reader(user_id) and app.shows_reading_now(user_id))
  );

-- Written only through set_reading_now, so a client can't backdate or spoof the clock.
grant select on public.reading_presence to authenticated;
grant all on public.reading_presence to service_role;

create function public.set_reading_now(p_book uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_book is null or not app.shows_reading_now(auth.uid()) then
    delete from public.reading_presence where user_id = auth.uid();
    return;
  end if;
  insert into public.reading_presence (user_id, book_id)
  values (auth.uid(), p_book)
  on conflict (user_id) do update
    set book_id = excluded.book_id,
        -- A new book (or a gap of 10+ minutes) starts a new sitting.
        started_at = case
          when public.reading_presence.book_id <> excluded.book_id
            or public.reading_presence.updated_at < now() - interval '10 minutes'
          then now()
          else public.reading_presence.started_at
        end,
        updated_at = now();
end;
$$;

revoke execute on function public.set_reading_now(uuid) from public, anon;
grant execute on function public.set_reading_now(uuid) to authenticated;

-- Turning the setting off clears any presence right away.
create function app.user_settings_clear_presence()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not new.show_reading_now then
    delete from public.reading_presence where user_id = new.user_id;
  end if;
  return new;
end;
$$;

create trigger user_settings_clear_presence after insert or update of show_reading_now on public.user_settings
  for each row execute function app.user_settings_clear_presence();

-- ---------------------------------------------------------------------------
-- Cheers
-- ---------------------------------------------------------------------------

create table public.cheers (
  id uuid primary key default gen_random_uuid(),
  progress_event_id bigint not null references public.progress_events (id) on delete cascade,
  from_user uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  -- Whose progress it is; filled from the event.
  to_user uuid not null references public.profiles (id) on delete cascade,
  emoji text not null,
  created_at timestamptz not null default now(),
  constraint cheers_emoji check (emoji in ('clap', 'fire', 'party')),
  constraint cheers_unique unique (progress_event_id, from_user, emoji)
);

create index cheers_to_user_idx on public.cheers (to_user, created_at desc);

create function app.cheers_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
begin
  select e.user_id into v_owner from public.progress_events e where e.id = new.progress_event_id;
  if v_owner is null or not app.can_see_reader(v_owner) then
    raise exception 'progress not found' using errcode = '42501';
  end if;
  if v_owner = auth.uid() then
    raise exception 'you can''t cheer your own progress' using errcode = '22023';
  end if;
  new.to_user := v_owner;
  return new;
end;
$$;

create trigger cheers_fill before insert on public.cheers
  for each row execute function app.cheers_fill();

alter table public.cheers enable row level security;

-- You see cheers on progress you can see (and the ones you got), never from someone across a block.
create policy cheers_select on public.cheers for select to authenticated
  using (
    not app.is_blocked_pair(auth.uid(), from_user)
    and (from_user = auth.uid() or to_user = auth.uid() or app.can_see_reader(to_user))
  );
create policy cheers_insert_own on public.cheers for insert to authenticated
  with check (from_user = auth.uid());
create policy cheers_delete_own on public.cheers for delete to authenticated
  using (from_user = auth.uid());

grant select, insert, delete on public.cheers to authenticated;
grant all on public.cheers to service_role;
