-- Speed (performance audit 2026-12-16).
--
-- 1. Time zone checks. Asking pg_catalog.pg_timezone_names whether a name exists reads the
--    whole time zone database from disk: 35 ms on a warm connection and about 270 ms on a
--    fresh one, measured on the live database. Home (achievement_board, friend_league), the
--    achievement check and duels paid it on every call. The names are now copied into
--    app.time_zone_names once and looked up by key (microseconds). A name missing from the
--    copy (a zone added by a later Postgres update) still falls back to the slow check, so
--    every name that was valid stays valid.
--
-- 2. Row level security. 102 policies compared columns with auth.uid(), which Postgres
--    re-ran for every row it checked. As (select auth.uid()) it runs once per query
--    (Supabase's fix for the auth_rls_initplan warning). Same rules, same results.

create table app.time_zone_names (name text primary key);
insert into app.time_zone_names (name) select z.name from pg_catalog.pg_timezone_names z on conflict do nothing;
alter table app.time_zone_names enable row level security;
-- Public knowledge (Postgres's list of zone names), readable by anyone signed in.
create policy time_zone_names_read on app.time_zone_names for select to authenticated, service_role using (true);
grant select on app.time_zone_names to authenticated, service_role;

-- True when Postgres knows the time zone name (the same answer as pg_timezone_names).
create function app.is_time_zone(p_tz text)
returns boolean
language plpgsql
stable
set search_path = ''
as $$
begin
  if p_tz is null then
    return false;
  end if;
  return exists (select 1 from app.time_zone_names t where t.name = p_tz)
    or exists (select 1 from pg_catalog.pg_timezone_names z where z.name = p_tz);
end;
$$;

create or replace function app.valid_tz(p_tz text)
returns text
language sql
stable
set search_path = ''
as $$
  select case when app.is_time_zone(p_tz) then p_tz else 'UTC' end;
$$;

create or replace function app.meetings_check_timezone()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not app.is_time_zone(new.timezone) then
    raise exception 'unknown time zone' using errcode = '22023';
  end if;
  return new;
end;
$$;

CREATE OR REPLACE FUNCTION public.achievement_board(p_user uuid, p_tz text DEFAULT 'UTC'::text)
 RETURNS TABLE(key text, category text, "position" integer, thresholds integer[], yearly boolean, hidden boolean, value numeric, levels integer[], earned_at timestamp with time zone, pinned boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
#variable_conflict use_column
declare
  v_values jsonb;
  v_pinned text[];
begin
  if auth.uid() is null or not app.can_see_reader(p_user) then
    return;
  end if;
  if not app.is_time_zone(p_tz) then
    p_tz := 'UTC';
  end if;
  v_values := app.achievement_values(p_user, p_tz);
  v_pinned := coalesce((select s.pinned_achievements from public.user_settings s where s.user_id = p_user), '{}');

  return query
    with lv as (
      select a.*,
        -- Levels from the live values, plus any already awarded (values can fall, e.g. a
        -- book taken off the shelf; earned achievements stay).
        (
          select coalesce(array_agg(distinct x order by x), '{}')
          from unnest(
            app.achievement_levels(a, v_values -> a.key)
            || coalesce((select array_agg(ua.level) from public.user_achievements ua where ua.user_id = p_user and ua.key = a.key), '{}')
          ) x
        ) as reached
      from public.achievements a
    )
    select lv.key, lv.category, lv.position, lv.thresholds, lv.yearly, lv.hidden,
      case when lv.yearly then jsonb_array_length(coalesce(v_values -> lv.key, '[]'))::numeric
           else coalesce((v_values ->> lv.key)::numeric, 0) end,
      lv.reached,
      (
        select max(ua.earned_at) from public.user_achievements ua
        where ua.user_id = p_user and ua.key = lv.key and ua.level = lv.reached[cardinality(lv.reached)]
      ),
      lv.key = any (v_pinned)
    from lv
    where not lv.hidden or cardinality(lv.reached) > 0
    order by lv.category, lv.position;
end;
$$;

-- ---------------------------------------------------------------------------
-- Row level security: auth.uid() once per query, not once per row
-- ---------------------------------------------------------------------------

alter policy blocks_delete_own on public.blocks
  using ((blocker_id = (select auth.uid())));

alter policy blocks_insert_own on public.blocks
  with check ((blocker_id = (select auth.uid())));

alter policy blocks_select_own on public.blocks
  using ((blocker_id = (select auth.uid())));

alter policy rounds_insert_admin on public.book_rounds
  with check ((app.is_club_admin(club_id) AND (created_by = (select auth.uid())) AND (status = 'nominating'::public.round_status)));

alter policy book_stacks_delete_own on public.book_stacks
  using ((user_id = (select auth.uid())));

alter policy book_stacks_insert_own on public.book_stacks
  with check ((user_id = (select auth.uid())));

alter policy book_stacks_select_own on public.book_stacks
  using ((user_id = (select auth.uid())));

alter policy book_stacks_update_own on public.book_stacks
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy buddy_read_members_select on public.buddy_read_members
  using ((app.in_buddy_read(buddy_read_id) AND (NOT app.is_blocked_pair((select auth.uid()), user_id))));

alter policy cheers_delete_own on public.cheers
  using ((from_user = (select auth.uid())));

alter policy cheers_insert_own on public.cheers
  with check ((from_user = (select auth.uid())));

alter policy cheers_select on public.cheers
  using (((NOT app.is_blocked_pair((select auth.uid()), from_user)) AND ((from_user = (select auth.uid())) OR (to_user = (select auth.uid())) OR app.can_see_reader(to_user))));

alter policy invites_insert_admin on public.club_invites
  with check (((created_by = (select auth.uid())) AND (use_count = 0) AND (revoked_at IS NULL) AND (((role = 'member'::public.club_role) AND app.is_club_admin(club_id)) OR (app.club_role_of(club_id) = 'owner'::public.club_role))));

alter policy club_member_invites_select on public.club_member_invites
  using ((((invitee_id = (select auth.uid())) AND ((inviter_id IS NULL) OR (NOT app.is_blocked_pair((select auth.uid()), inviter_id)))) OR app.is_club_admin(club_id)));

alter policy memberships_delete on public.club_memberships
  using (((role <> 'owner'::public.club_role) AND ((user_id = (select auth.uid())) OR (app.club_role_of(club_id) = 'owner'::public.club_role) OR ((app.club_role_of(club_id) = 'admin'::public.club_role) AND (role = 'member'::public.club_role)))));

alter policy club_quest_members_select_own on public.club_quest_members
  using ((user_id = (select auth.uid())));

alter policy club_wishlists_delete_own on public.club_wishlists
  using ((user_id = (select auth.uid())));

alter policy club_wishlists_insert_own on public.club_wishlists
  with check (((user_id = (select auth.uid())) AND app.is_club_member(club_id) AND ((collection_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.collections c
  WHERE ((c.id = club_wishlists.collection_id) AND (c.user_id = (select auth.uid()))))))));

alter policy club_wishlists_select on public.club_wishlists
  using ((app.is_club_member(club_id) AND (NOT app.is_blocked_pair((select auth.uid()), user_id))));

alter policy club_wishlists_update_own on public.club_wishlists
  using ((user_id = (select auth.uid())))
  with check (((user_id = (select auth.uid())) AND app.is_club_member(club_id) AND ((collection_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.collections c
  WHERE ((c.id = club_wishlists.collection_id) AND (c.user_id = (select auth.uid()))))))));

alter policy clubs_insert on public.clubs
  with check ((created_by = (select auth.uid())));

alter policy collection_books_delete_own on public.collection_books
  using ((EXISTS ( SELECT 1
   FROM public.collections c
  WHERE ((c.id = collection_books.collection_id) AND (c.user_id = (select auth.uid()))))));

alter policy collection_books_insert_own on public.collection_books
  with check (((EXISTS ( SELECT 1
   FROM public.collections c
  WHERE ((c.id = collection_books.collection_id) AND (c.user_id = (select auth.uid()))))) AND (EXISTS ( SELECT 1
   FROM public.user_books ub
  WHERE ((ub.id = collection_books.user_book_id) AND (ub.user_id = (select auth.uid())))))));

alter policy collection_books_update_own on public.collection_books
  using ((EXISTS ( SELECT 1
   FROM public.collections c
  WHERE ((c.id = collection_books.collection_id) AND (c.user_id = (select auth.uid()))))))
  with check (((EXISTS ( SELECT 1
   FROM public.collections c
  WHERE ((c.id = collection_books.collection_id) AND (c.user_id = (select auth.uid()))))) AND (EXISTS ( SELECT 1
   FROM public.user_books ub
  WHERE ((ub.id = collection_books.user_book_id) AND (ub.user_id = (select auth.uid())))))));

alter policy collections_delete_own on public.collections
  using ((user_id = (select auth.uid())));

alter policy collections_insert_own on public.collections
  with check ((user_id = (select auth.uid())));

alter policy collections_update_own on public.collections
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy comment_reactions_delete_own on public.comment_reactions
  using ((user_id = (select auth.uid())));

alter policy comment_reactions_insert_own on public.comment_reactions
  with check (((user_id = (select auth.uid())) AND (EXISTS ( SELECT 1
   FROM public.comments c
  WHERE ((c.id = comment_reactions.comment_id) AND (c.deleted_at IS NULL))))));

alter policy comment_reactions_select on public.comment_reactions
  using (((NOT app.is_blocked_pair((select auth.uid()), user_id)) AND (EXISTS ( SELECT 1
   FROM public.comments c
  WHERE (c.id = comment_reactions.comment_id)))));

alter policy comments_insert_member on public.comments
  with check ((app.is_club_member(club_id) AND (author_id = (select auth.uid()))));

alter policy comments_select on public.comments
  using ((app.is_club_member(club_id) AND ((author_id = (select auth.uid())) OR ((anchor_percent <= app.viewer_position(book_id)) AND (NOT app.hidden_by_block(author_id, club_id)) AND ((hidden_at IS NULL) OR app.is_club_admin(club_id))))));

alter policy comments_update on public.comments
  using (((author_id = (select auth.uid())) OR app.is_club_admin(club_id)));

alter policy discovery_dismissals_delete_own on public.discovery_dismissals
  using ((user_id = (select auth.uid())));

alter policy discovery_dismissals_insert_own on public.discovery_dismissals
  with check ((user_id = (select auth.uid())));

alter policy discovery_dismissals_select_own on public.discovery_dismissals
  using ((user_id = (select auth.uid())));

alter policy discovery_dismissals_update_own on public.discovery_dismissals
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy discussion_visits_select_own on public.discussion_visits
  using ((user_id = (select auth.uid())));

alter policy duels_select on public.duels
  using (((((select auth.uid()) = challenger_id) OR ((select auth.uid()) = opponent_id)) AND (NOT app.is_blocked_pair(challenger_id, opponent_id))));

alter policy friend_notes_delete on public.friend_notes
  using (((author_id = (select auth.uid())) OR (recipient_id = (select auth.uid()))));

alter policy friend_notes_insert on public.friend_notes
  with check (((author_id = (select auth.uid())) AND (recipient_id <> (select auth.uid())) AND (NOT app.is_blocked_pair((select auth.uid()), recipient_id)) AND (app.are_friends((select auth.uid()), recipient_id) OR app.shares_buddy_read((select auth.uid()), recipient_id, book_id))));

alter policy friend_notes_select on public.friend_notes
  using (((author_id = (select auth.uid())) OR ((recipient_id = (select auth.uid())) AND (NOT app.is_blocked_pair(author_id, recipient_id)) AND ((kind = 'recommend'::text) OR (reached_at IS NOT NULL) OR (percent <= COALESCE(( SELECT p.pos
   FROM app.my_book_positions() p(k, pos)
  WHERE (p.k = app.book_key(friend_notes.book_id))), ('-1'::integer)::numeric))))));

alter policy friendships_accept on public.friendships
  using (((addressee_id = (select auth.uid())) AND (status = 'pending'::public.friendship_status)))
  with check ((addressee_id = (select auth.uid())));

alter policy friendships_delete_party on public.friendships
  using ((((select auth.uid()) = requester_id) OR ((select auth.uid()) = addressee_id)));

alter policy friendships_request on public.friendships
  with check (((requester_id = (select auth.uid())) AND (status = 'pending'::public.friendship_status) AND (NOT app.is_blocked_pair(requester_id, addressee_id)) AND app.accepts_friend_request(requester_id, addressee_id)));

alter policy friendships_select_party on public.friendships
  using ((((select auth.uid()) = requester_id) OR ((select auth.uid()) = addressee_id)));

alter policy guestbook_delete on public.guestbook_entries
  using (((profile_id = (select auth.uid())) OR (author_id = (select auth.uid()))));

alter policy guestbook_insert_friends on public.guestbook_entries
  with check (((author_id = (select auth.uid())) AND (profile_id <> (select auth.uid())) AND app.are_friends((select auth.uid()), profile_id) AND (NOT app.is_blocked_pair((select auth.uid()), profile_id))));

alter policy guestbook_select on public.guestbook_entries
  using (((author_id = (select auth.uid())) OR ((NOT app.is_blocked_pair(profile_id, author_id)) AND ((profile_id = (select auth.uid())) OR (app.can_see_reader(profile_id) AND (NOT app.is_blocked_pair((select auth.uid()), author_id)))))));

alter policy imports_select_own on public.imports
  using ((user_id = (select auth.uid())));

alter policy league_results_select_own on public.league_results
  using ((user_id = (select auth.uid())));

alter policy rsvps_delete_own on public.meeting_rsvps
  using ((user_id = (select auth.uid())));

alter policy rsvps_insert_own on public.meeting_rsvps
  with check (((user_id = (select auth.uid())) AND app.is_club_member(app.meeting_club(meeting_id))));

alter policy rsvps_update_own on public.meeting_rsvps
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy meetings_insert_admin on public.meetings
  with check ((app.is_club_admin(club_id) AND (created_by = (select auth.uid()))));

alter policy notifications_delete_own on public.notifications
  using ((user_id = (select auth.uid())));

alter policy notifications_select_own on public.notifications
  using ((user_id = (select auth.uid())));

alter policy notifications_update_own on public.notifications
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy poll_votes_delete_own on public.poll_votes
  using (((user_id = (select auth.uid())) AND app.poll_is_open(poll_id)));

alter policy poll_votes_insert_own on public.poll_votes
  with check (((user_id = (select auth.uid())) AND app.is_club_member(app.poll_club(poll_id))));

alter policy poll_votes_select on public.poll_votes
  using ((app.is_club_member(app.poll_club(poll_id)) AND (NOT app.is_blocked_pair((select auth.uid()), user_id))));

alter policy polls_delete on public.polls
  using (((created_by = (select auth.uid())) OR app.is_club_admin(club_id)));

alter policy polls_update on public.polls
  using (((created_by = (select auth.uid())) OR app.is_club_admin(club_id)))
  with check (((created_by = (select auth.uid())) OR app.is_club_admin(club_id)));

alter policy profile_pages_insert_own on public.profile_pages
  with check ((user_id = (select auth.uid())));

alter policy profile_pages_select_own on public.profile_pages
  using ((user_id = (select auth.uid())));

alter policy profile_pages_update_own on public.profile_pages
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy profiles_select on public.profiles
  using (((id = (select auth.uid())) OR (NOT app.is_blocked_pair((select auth.uid()), id))));

alter policy profiles_update_self on public.profiles
  using ((id = (select auth.uid())))
  with check ((id = (select auth.uid())));

alter policy progress_delete_own on public.progress_events
  using ((user_id = (select auth.uid())));

alter policy progress_insert_own on public.progress_events
  with check ((user_id = (select auth.uid())));

alter policy push_devices_delete_own on public.push_devices
  using ((user_id = (select auth.uid())));

alter policy push_devices_select_own on public.push_devices
  using ((user_id = (select auth.uid())));

alter policy quotes_delete_own on public.quotes
  using ((user_id = (select auth.uid())));

alter policy quotes_insert_own on public.quotes
  with check ((user_id = (select auth.uid())));

alter policy quotes_select on public.quotes
  using (((user_id = (select auth.uid())) OR ((visibility = 'shelf'::text) AND (user_id IN ( SELECT app.visible_readers() AS visible_readers)) AND (percent <= COALESCE(( SELECT p.pos
   FROM app.my_book_positions() p(k, pos)
  WHERE (p.k = app.book_key(quotes.book_id))), (100)::numeric)))));

alter policy quotes_update_own on public.quotes
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy reader_picks_select_own on public.reader_picks
  using ((user_id = (select auth.uid())));

alter policy reader_tastes_delete_own on public.reader_tastes
  using ((user_id = (select auth.uid())));

alter policy reader_tastes_insert_own on public.reader_tastes
  with check ((user_id = (select auth.uid())));

alter policy reader_tastes_select_own on public.reader_tastes
  using ((user_id = (select auth.uid())));

alter policy reader_tastes_update_own on public.reader_tastes
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy reading_goals_delete_own on public.reading_goals
  using ((user_id = (select auth.uid())));

alter policy reading_goals_insert_own on public.reading_goals
  with check ((user_id = (select auth.uid())));

alter policy reading_goals_update_own on public.reading_goals
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy reading_presence_select on public.reading_presence
  using (((user_id = (select auth.uid())) OR (app.can_see_reader(user_id) AND app.shows_reading_now(user_id))));

alter policy reports_insert on public.reports
  with check ((reporter_id = (select auth.uid())));

alter policy reports_select on public.reports
  using (((reporter_id = (select auth.uid())) OR ((club_id IS NOT NULL) AND app.is_club_admin(club_id))));

alter policy ballots_delete_own on public.round_ballots
  using (((user_id = (select auth.uid())) AND (app.round_status_of(round_id) = 'voting'::public.round_status)));

alter policy ballots_insert_own on public.round_ballots
  with check (((user_id = (select auth.uid())) AND app.is_club_member(app.round_club(round_id))));

alter policy ballots_select_own on public.round_ballots
  using ((user_id = (select auth.uid())));

alter policy ballots_update_own on public.round_ballots
  using (((user_id = (select auth.uid())) AND app.is_club_member(app.round_club(round_id))))
  with check (((user_id = (select auth.uid())) AND app.is_club_member(app.round_club(round_id))));

alter policy nominations_delete on public.round_nominations
  using ((((nominated_by = (select auth.uid())) AND (app.round_status_of(round_id) = 'nominating'::public.round_status)) OR app.is_club_admin(app.round_club(round_id))));

alter policy nominations_insert_member on public.round_nominations
  with check ((app.is_club_member(app.round_club(round_id)) AND (nominated_by = (select auth.uid()))));

alter policy top_books_delete_own on public.top_books
  using ((user_id = (select auth.uid())));

alter policy top_books_insert_own on public.top_books
  with check ((user_id = (select auth.uid())));

alter policy top_books_select_own on public.top_books
  using ((user_id = (select auth.uid())));

alter policy user_books_delete_own on public.user_books
  using ((user_id = (select auth.uid())));

alter policy user_books_insert_own on public.user_books
  with check ((user_id = (select auth.uid())));

alter policy user_books_update_own on public.user_books
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));

alter policy user_settings_insert_own on public.user_settings
  with check ((user_id = (select auth.uid())));

alter policy user_settings_select_own on public.user_settings
  using ((user_id = (select auth.uid())));

alter policy user_settings_update_own on public.user_settings
  using ((user_id = (select auth.uid())))
  with check ((user_id = (select auth.uid())));
