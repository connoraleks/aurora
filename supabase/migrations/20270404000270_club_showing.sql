-- Sharing what a club is voting on, or has up next, with people who aren't in it.
--
-- A share is a picture and a link. The link is an ordinary invite (club_invites, /join/CODE)
-- marked `for_share`, so joining, expiry, use limits and an admin's "Revoke" are the ones that
-- were already there. What the mark adds: whoever holds the code also sees the books, with or
-- without an account. An invite made the old way shows the club's name and look, as before.
--
-- What it shows is what the club is doing now, not what it was doing when the link was made:
-- the books in the open round, or Up next while no round is open. It never says who is in the
-- club, who suggested a book, what they wrote about it, or how the vote is going.
--
-- Who may share: the owner and admins, and every member once an admin switches that on
-- (clubs.members_share, off to begin with).

alter table public.clubs add column members_share boolean not null default false;
comment on column public.clubs.members_share is 'Whether every member may share the club''s vote and Up next with a link anyone can join from. Admins always may.';

alter table public.club_invites add column for_share boolean not null default false;
comment on column public.club_invites.for_share is 'Made by share_club_link(): the code also shows the books up for vote, or up next.';

create function app.may_share_club(p_club uuid, p_user uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.club_memberships m
    join public.clubs c on c.id = m.club_id
    where m.club_id = p_club and m.user_id = p_user
      and (m.role in ('owner', 'admin') or c.members_share)
  );
$$;
revoke execute on function app.may_share_club(uuid, uuid) from public, anon, authenticated;

/** What the club is choosing or has lined up. Checks nothing: callers decide who may ask. */
create function app.club_showing(p_club uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with round as (
    select r.id, r.status, r.title
    from public.book_rounds r
    where r.club_id = p_club and r.status <> 'closed'
  ),
  shown as (
    -- A book in a vote is nobody's in particular: your own cover if you have it.
    select b.id, b.title, b.authors, public.cover_for(b.id, auth.uid()) as cover_url,
      b.page_count, b.subjects, b.comic_kind,
      row_number() over (order by n.created_at, n.id) as place
    from round r
    join public.round_nominations n on n.round_id = r.id
    join public.books b on b.id = n.book_id
    union all
    -- A club's book wears the club's cover. Newest first, as on the club's Books page.
    select b.id, b.title, b.authors, b.cover_url, b.page_count, b.subjects, b.comic_kind,
      row_number() over (order by cb.created_at desc, cb.id)
    from public.club_books cb
    cross join lateral public.shown_book(cb) b
    where cb.club_id = p_club and cb.status = 'upcoming' and not exists (select 1 from round)
  )
  select jsonb_build_object(
    'stage', coalesce((select r.status::text from round r), 'up_next'),
    'title', (select r.title from round r),
    'total', (select count(*)::int from shown),
    'books', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'title', s.title, 'authors', s.authors, 'cover_url', s.cover_url,
        'page_count', s.page_count, 'subjects', s.subjects, 'comic_kind', s.comic_kind
      ) order by s.place)
      from shown s where s.place <= 12
    ), '[]'::jsonb)
  );
$$;
revoke execute on function app.club_showing(uuid) from public, anon, authenticated;

/** The same for a member, with whether they may share it. Null outside the club. */
create function public.club_showing(p_club uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.club_showing(p_club) || jsonb_build_object('can_share', app.may_share_club(p_club))
  where app.is_club_member(p_club);
$$;
revoke execute on function public.club_showing(uuid) from public, anon;
grant execute on function public.club_showing(uuid) to authenticated;

/**
 * Your link to share. The last one you made, while it has two weeks and some places left in it,
 * so sharing the same vote ten times leaves one link for an admin to look after.
 */
create function public.share_club_link(p_club uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
begin
  if not app.may_share_club(p_club) then
    raise exception 'club_share_not_allowed' using errcode = '42501';
  end if;
  -- Two taps at once wait here for each other and get the same link.
  perform pg_advisory_xact_lock(hashtextextended('club_share:' || p_club::text || auth.uid()::text, 0));
  select i.code into v_code
  from public.club_invites i
  where i.club_id = p_club and i.created_by = auth.uid() and i.for_share and i.role = 'member'
    and i.revoked_at is null
    and i.expires_at > now() + interval '14 days'
    and (i.max_uses is null or i.use_count + 10 <= i.max_uses)
  order by i.created_at desc
  limit 1;
  if v_code is null then
    insert into public.club_invites (club_id, role, max_uses, expires_at, for_share)
    values (p_club, 'member', 100, now() + interval '30 days', true)
    returning code into v_code;
  end if;
  return v_code;
end;
$$;
revoke execute on function public.share_club_link(uuid) from public, anon;
grant execute on function public.share_club_link(uuid) to authenticated;

-- A link outlives the person's right to share it only by mistake: switching members' sharing
-- off, leaving, being removed or no longer being an admin stops the links they shared.
create function app.stop_club_share_links()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'clubs' then
    update public.club_invites i set revoked_at = now()
    where i.club_id = new.id and i.for_share and i.revoked_at is null
      and not app.may_share_club(i.club_id, i.created_by);
  else
    update public.club_invites i set revoked_at = now()
    where i.club_id = old.club_id and i.created_by = old.user_id and i.for_share and i.revoked_at is null
      and not app.may_share_club(old.club_id, old.user_id);
  end if;
  return null;
end;
$$;
revoke execute on function app.stop_club_share_links() from public, anon, authenticated;

create trigger clubs_stop_share_links after update of members_share on public.clubs
  for each row when (old.members_share and not new.members_share)
  execute function app.stop_club_share_links();
create trigger club_memberships_stop_share_links after delete or update of role on public.club_memberships
  for each row execute function app.stop_club_share_links();

-- The invite page asks one question and gets it all. The return type grows, so the function is
-- replaced; older apps read the columns they know by name. `showing` is null for an invite that
-- wasn't made to be shared.
drop function public.preview_club_invite(text);

create function public.preview_club_invite(p_code text)
returns table (club_id uuid, club_name text, member_count bigint, role public.club_role, emblem jsonb, motto text, showing jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  select c.id, c.name,
    (select count(*) from public.club_memberships m where m.club_id = c.id),
    i.role,
    c.emblem,
    c.motto,
    case when i.for_share then app.club_showing(c.id) end
  from public.club_invites i
  join public.clubs c on c.id = i.club_id
  where i.code = upper(trim(p_code))
    and i.revoked_at is null
    and i.expires_at > now()
    and (i.max_uses is null or i.use_count < i.max_uses);
$$;

revoke all on function public.preview_club_invite(text) from public;
grant execute on function public.preview_club_invite(text) to anon, authenticated;
