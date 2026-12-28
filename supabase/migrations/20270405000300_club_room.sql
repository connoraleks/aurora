-- The club room: the club's page as a place of pride (thread "Make the club page a place of
-- pride"). The card at the top of a club's page is a room: this week's book on a lit shelf, with
-- keepsakes beside it and the members' portraits below, then what the club has read.
--
-- 1. How the room is decorated: a shelf and up to two keepsakes, one at each end of it. They
--    live on clubs beside the emblem and motto: members read them (clubs_select_member), the
--    owner and admins change them (clubs_update_admin). A plant and a candle are there from the
--    start; any other keepsake has to be one the person putting it out has earned, as on their
--    own shelves. What an admin put out stays when they leave: it's the club's now.
-- 2. public.club_room(): the books members have in common, and how much they have read.

alter table public.clubs
  add column room_shelf text not null default 'glass',
  add column room_keepsakes text[] not null default '{candle,plant}',
  add constraint clubs_room_shelf check (room_shelf in ('oak', 'walnut', 'white', 'glass')),
  add constraint clubs_room_keepsakes check (coalesce(app.is_keepsake_list(room_keepsakes) and cardinality(room_keepsakes) <= 2, false));

comment on column public.clubs.room_shelf is 'The shelves in the club''s room: oak, walnut, white or glass.';
comment on column public.clubs.room_keepsakes is 'Up to two keepsakes on the room''s top shelf: the first at its left end, the second at its right.';

create function app.club_room_keepsakes_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_had text[] := case when tg_op = 'UPDATE' then old.room_keepsakes else '{}'::text[] end;
begin
  if auth.uid() is not null and exists (
    select 1 from unnest(new.room_keepsakes) as k
    where k not in ('plant', 'candle')
      and k <> all (v_had)
      and not exists (
        select 1 from public.user_achievements a
        where a.user_id = auth.uid() and a.key = app.keepsake_stamp(k)
      )
  ) then
    raise exception 'keepsake not earned' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke execute on function app.club_room_keepsakes_check() from public, anon, authenticated;

create trigger clubs_room_keepsakes_check before insert or update of room_keepsakes on public.clubs
  for each row execute function app.club_room_keepsakes_check();

-- What a member sees of their club's reading, or null for someone who isn't in it:
--   { "since": the day the club was made, "founder": user id or null,
--     "books_read": finished books of the members the viewer may see,
--     "members": [ { "id", "this_year", "all_time" } ],
--     "shared_count": int,
--     "shared": [ { "id", "title", "authors", "cover_url", "readers": [user ids] } ] }
--
-- Who may see what is the rule of 20270317000100_my_people.sql: the shared books come from the
-- viewer's own copies and app.shared_copies(), so a member who hides their reading, or is in a
-- block with the viewer, counts for nothing here, and nobody's private copy is ever named: not
-- the viewer's own either, since this is a page about the club. The numbers name no book and are
-- those of reader_summary(): private copies count, single issues of a comic don't.
create function public.club_room(p_club uuid, p_tz text default 'UTC')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_members uuid[];
  v_readers uuid[];
  v_year int := extract(year from now() at time zone p_tz)::int;
  v_club record;
  v_counts jsonb;
  v_read int;
  v_total int;
  v_shared jsonb;
begin
  if v_user is null or not app.is_club_member(p_club) then
    return null;
  end if;
  select c.created_at, c.created_by into v_club from public.clubs c where c.id = p_club;
  select coalesce(array_agg(m.user_id), '{}') into v_members from public.club_memberships m where m.club_id = p_club;
  select coalesce(array_agg(m), '{}') into v_readers from unnest(v_members) as m where m = v_user or app.can_see_reader(m);

  with counts as (
    select r.id,
      count(ub.book_id) filter (where extract(year from ub.finished_on) = v_year)::int as this_year,
      count(ub.book_id)::int as all_time
    from unnest(v_readers) as r(id)
    left join (
      select u.user_id, u.book_id, u.finished_on
      from public.user_books u
      join public.books b on b.id = u.book_id and b.comic_kind is distinct from 'issue'
      where u.user_id = any (v_readers) and u.status = 'finished'
    ) ub on ub.user_id = r.id
    group by r.id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'this_year', c.this_year, 'all_time', c.all_time) order by c.id), '[]'::jsonb),
    coalesce(sum(c.all_time), 0)::int
  into v_counts, v_read
  from counts c;

  with copies as (
    select ub.user_id, ub.book_id, ub.finished_on
    from public.user_books ub
    where ub.user_id = v_user and not ub.private and ub.status = 'finished'
    union all
    select ub.user_id, ub.book_id, ub.finished_on
    from app.shared_copies() ub
    where ub.status = 'finished' and ub.user_id = any (v_members)
  ),
  keyed as (
    -- Editions of one work are one book.
    select c.*, app.book_match_key(b.open_library_id, b.title, b.authors) as k
    from copies c
    join public.books b on b.id = c.book_id
    where b.comic_kind is distinct from 'issue'
  ),
  works as (
    select k.k,
      array_agg(distinct k.user_id) as readers,
      max(k.finished_on) as last,
      -- The edition shown: the viewer's own, or else one of the others'.
      (array_agg(k.book_id order by (k.user_id = v_user) desc, k.finished_on desc nulls last, k.book_id))[1] as book_id
    from keyed k
    group by k.k
    having count(distinct k.user_id) >= 2
  ),
  placed as (
    select w.*, row_number() over (order by cardinality(w.readers) desc, w.last desc nulls last, w.book_id) as place
    from works w
  )
  select (select count(*) from works)::int,
    coalesce(jsonb_agg(jsonb_build_object(
      'id', b.id,
      'title', b.title,
      'authors', to_jsonb(b.authors),
      -- A book on its own (rule 3): your own cover if you have it.
      'cover_url', public.cover_for(b.id, v_user),
      'readers', to_jsonb(p.readers)
    ) order by p.place), '[]'::jsonb)
  into v_total, v_shared
  from placed p
  join public.books b on b.id = p.book_id
  where p.place <= 60;

  return jsonb_build_object(
    'since', v_club.created_at,
    'founder', case when v_club.created_by = any (v_members) then v_club.created_by end,
    'books_read', v_read,
    'members', v_counts,
    'shared_count', v_total,
    'shared', v_shared
  );
end;
$$;

revoke execute on function public.club_room(uuid, text) from public, anon;
grant execute on function public.club_room(uuid, text) to authenticated;
