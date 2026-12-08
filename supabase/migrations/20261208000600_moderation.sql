-- Reporting (App Store guideline 1.2: report, block, filter).
-- Block lives in 20261208000200_people.sql; filtering is a per-user profile setting
-- applied by every client (see src/domain/moderation.ts).

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid references public.profiles (id) on delete set null default auth.uid(),
  subject_type public.report_subject not null,
  subject_id uuid not null,
  -- Set by trigger when the subject belongs to a club, so that club's admins can act.
  club_id uuid references public.clubs (id) on delete cascade,
  reason public.report_reason not null,
  details text,
  status public.report_status not null default 'open',
  resolved_by uuid references public.profiles (id) on delete set null,
  resolved_at timestamptz,
  resolution_note text,
  created_at timestamptz not null default now(),
  constraint reports_details_length check (details is null or char_length(details) <= 2000),
  constraint reports_note_length check (resolution_note is null or char_length(resolution_note) <= 2000)
);

create index reports_club_status_idx on public.reports (club_id, status);
create unique index reports_one_open_per_reporter
  on public.reports (reporter_id, subject_type, subject_id) where status = 'open';

create function app.reports_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.reporter_id := auth.uid();
  new.status := 'open';
  new.resolved_by := null;
  new.resolved_at := null;
  new.resolution_note := null;
  new.club_id := case new.subject_type
    when 'comment' then (select club_id from public.comments where id = new.subject_id)
    when 'meeting' then (select club_id from public.meetings where id = new.subject_id)
    -- Club-level reports go to app operators, not the club's own admins.
    else null
  end;

  if new.subject_type = 'comment' and new.club_id is null then
    raise exception 'unknown comment' using errcode = '23503';
  end if;
  if new.subject_type = 'meeting' and new.club_id is null then
    raise exception 'unknown meeting' using errcode = '23503';
  end if;
  if new.subject_type = 'user' and not exists (select 1 from public.profiles where id = new.subject_id) then
    raise exception 'unknown user' using errcode = '23503';
  end if;
  if new.subject_type = 'club' and not exists (select 1 from public.clubs where id = new.subject_id) then
    raise exception 'unknown club' using errcode = '23503';
  end if;
  -- You can only report what you can see.
  if new.club_id is not null and not app.is_club_member(new.club_id) then
    raise exception 'not a member of that club' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger reports_fill before insert on public.reports
  for each row execute function app.reports_fill();

create function app.reports_resolve()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status <> old.status and new.status <> 'open' then
    new.resolved_by := auth.uid();
    new.resolved_at := now();
  end if;
  return new;
end;
$$;

create trigger reports_resolve before update on public.reports
  for each row execute function app.reports_resolve();

alter table public.reports enable row level security;

create policy reports_insert on public.reports for insert to authenticated
  with check (reporter_id = auth.uid());
create policy reports_select on public.reports for select to authenticated
  using (reporter_id = auth.uid() or (club_id is not null and app.is_club_admin(club_id)));

revoke update on public.reports from authenticated;
grant update (status, resolution_note) on public.reports to authenticated;
create policy reports_update_admin on public.reports for update to authenticated
  using (club_id is not null and app.is_club_admin(club_id))
  with check (club_id is not null and app.is_club_admin(club_id));
