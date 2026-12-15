-- Security scan 2026-12-15 (findings F8, F9, F20, F22, F31): club admins could do more
-- than the app lets them.
--
-- F8   clubs.created_by and meetings.created_by can't be changed. They name who is
--      responsible in the operators' reports inbox, so an admin could pin their own club
--      or meeting on someone else and get that person suspended.
-- F9   Only the owner changes roles (the app already says "the owner makes admins"); an
--      admin could demote the other admins and then remove them.
-- F20  A ballot can't be moved to another round, and only current members can vote.
-- F22  A comment whose author deleted their account has no author: admins can hide it,
--      but nobody can rewrite or delete its text.
-- F31  An invite's creation time is the server's, so the 90-day expiry limit holds.

-- F8 ----------------------------------------------------------------------------------------

create function app.keep_created_by()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.created_by := old.created_by;
  return new;
end;
$$;

create trigger clubs_keep_created_by before update of created_by on public.clubs
  for each row execute function app.keep_created_by();
create trigger meetings_keep_created_by before update of created_by on public.meetings
  for each row execute function app.keep_created_by();

-- F9 ----------------------------------------------------------------------------------------

create or replace function public.set_club_member_role(p_club uuid, p_user uuid, p_role public.club_role)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_my_role public.club_role := app.club_role_of(p_club);
  v_their_role public.club_role := app.club_role_of(p_club, p_user);
begin
  if p_role = 'owner' then
    raise exception 'use transfer_club_ownership' using errcode = '22023';
  end if;
  if v_their_role is null then
    raise exception 'not a member' using errcode = 'P0002';
  end if;
  if v_my_role is distinct from 'owner' or v_their_role = 'owner' then
    raise exception 'only the owner changes roles' using errcode = '42501';
  end if;
  update public.club_memberships set role = p_role where club_id = p_club and user_id = p_user;
end;
$$;

-- F20 ---------------------------------------------------------------------------------------

create or replace function app.round_ballots_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.round_id is distinct from old.round_id then
    raise exception 'a ballot stays in its round' using errcode = '42501';
  end if;
  if auth.uid() is not null and not app.is_club_member(app.round_club(new.round_id)) then
    raise exception 'only club members can vote' using errcode = '42501';
  end if;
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

drop policy ballots_update_own on public.round_ballots;
create policy ballots_update_own on public.round_ballots for update to authenticated
  using (user_id = auth.uid() and app.is_club_member(app.round_club(round_id)))
  with check (user_id = auth.uid() and app.is_club_member(app.round_club(round_id)));

-- F22 ---------------------------------------------------------------------------------------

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

  if (new.club_book_id, new.club_id, new.book_id, new.author_id, new.parent_id, new.created_at)
     is distinct from (old.club_book_id, old.club_id, old.book_id, old.author_id, old.parent_id, old.created_at) then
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

-- F31 ---------------------------------------------------------------------------------------

create function app.club_invites_server_fields()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is not null then
    new.created_at := now();
    new.use_count := 0;
  end if;
  return new;
end;
$$;

create trigger club_invites_server_fields before insert on public.club_invites
  for each row execute function app.club_invites_server_fields();
