-- Explicit table privileges for the Data API roles.
--
-- Supabase no longer grants select/insert/update/delete on public tables to `anon` and
-- `authenticated` automatically (new projects from 30 May 2026, all projects from
-- 30 October 2026). Without these grants every query from the app fails with
-- "permission denied" before RLS is even consulted.
--
-- Each grant matches the commands that table's RLS policies allow, so RLS stays the
-- thing that decides which rows a user sees. Tables whose UPDATE is limited to certain
-- columns (profiles, club_invites, reports) already have column grants in their own
-- migrations and get no table-wide UPDATE here. Writes that only go through security
-- definer functions or triggers (profiles insert, club_memberships insert/update) are
-- not granted. `anon` gets nothing: signed-out visitors only call preview_club_invite.

grant select                         on public.profiles        to authenticated;
grant select, insert, delete         on public.blocks          to authenticated;
grant select, insert, update, delete on public.friendships     to authenticated;

grant select, insert, update, delete on public.clubs           to authenticated;
grant select, delete                 on public.club_memberships to authenticated;
grant select, insert                 on public.club_invites    to authenticated;

grant select, insert                 on public.books           to authenticated;
grant select, insert, update, delete on public.user_books      to authenticated;
grant select, insert, delete         on public.progress_events to authenticated;
grant select, insert, update, delete on public.club_books      to authenticated;

grant select, insert, update, delete on public.meetings        to authenticated;
grant select, insert, update, delete on public.meeting_rsvps   to authenticated;
grant select, insert, update         on public.comments        to authenticated;

grant select, insert                 on public.reports         to authenticated;

-- progress_events.id is an identity column.
grant usage on all sequences in schema public to authenticated;

-- Server-side jobs using the secret key bypass RLS and need full access.
grant all on all tables    in schema public to service_role;
grant all on all sequences in schema public to service_role;
