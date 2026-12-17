-- Club look (thread "Build profile showcases and favorites", personalization idea 11).
-- A club gets an emblem and a motto of its own. The emblem is a bookplate (the same frames,
-- inks, drawings and initials a reader picks from, checked by app.is_bookplate), so nothing
-- is uploaded; the motto is one short line, printed in the emblem's ink.
--
-- They live on clubs, beside the name they sit under: members read them (clubs_select_member)
-- and the owner and admins change them (clubs_update_admin), like the name and description.

alter table public.clubs
  add column emblem jsonb,
  add column motto text,
  add constraint clubs_emblem check (emblem is null or app.is_bookplate(emblem)),
  -- One trimmed line of at most 60 characters.
  add constraint clubs_motto check (
    motto is null
    or (char_length(motto) between 1 and 60 and motto = btrim(motto) and motto !~ '[\n\r\t]')
  );

comment on column public.clubs.emblem is 'The club''s emblem: a bookplate object (frame, ink, motif, initials), or null for none.';
comment on column public.clubs.motto is 'The club''s motto: one line of at most 60 characters, or null for none.';

-- Someone holding an invite code sees the club's look with its name, signed out too, so the
-- invite page can show it. The return type grows, so the function is replaced; older apps
-- read the columns they know by name.
drop function public.preview_club_invite(text);

create function public.preview_club_invite(p_code text)
returns table (club_id uuid, club_name text, member_count bigint, role public.club_role, emblem jsonb, motto text)
language sql
stable
security definer
set search_path = ''
as $$
  select c.id, c.name,
    (select count(*) from public.club_memberships m where m.club_id = c.id),
    i.role,
    c.emblem,
    c.motto
  from public.club_invites i
  join public.clubs c on c.id = i.club_id
  where i.code = upper(trim(p_code))
    and i.revoked_at is null
    and i.expires_at > now()
    and (i.max_uses is null or i.use_count < i.max_uses);
$$;

revoke all on function public.preview_club_invite(text) from public;
grant execute on function public.preview_club_invite(text) to anon, authenticated;
