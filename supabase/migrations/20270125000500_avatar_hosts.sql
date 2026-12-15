-- Security scan 2026-12-15 (findings F1, F2): a profile photo could be set, straight
-- through the API, to any web address. Everyone who saw that person (friend requests,
-- clubs, comments) then loaded it, telling that site their IP address and when they were
-- on. The website and the iPhone app only ever save a photo the person uploaded to
-- avatars/<their id>/, so the database now insists on that. Clubs have no photo upload,
-- so a club photo can only be one stored with this project.

create function app.is_uploaded_avatar(p_url text, p_user uuid)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_url ~ (
    '^(https://[a-z0-9-]+\.supabase\.co|http://127\.0\.0\.1:54321)/storage/v1/object/public/avatars/'
    || p_user::text
    || '/[A-Za-z0-9_-]{1,80}\.(jpg|jpeg|png|webp)$'
  );
$$;

-- Anything else already saved goes (the person falls back to their initials).
update public.profiles set avatar_url = null
where avatar_url is not null and not app.is_uploaded_avatar(avatar_url, id);
update public.clubs set avatar_url = null
where avatar_url is not null
  and avatar_url !~ '^(https://[a-z0-9-]+\.supabase\.co|http://127\.0\.0\.1:54321)/storage/v1/object/public/';

alter table public.profiles
  add constraint profiles_avatar_url_uploaded check (avatar_url is null or app.is_uploaded_avatar(avatar_url, id));
alter table public.clubs
  add constraint clubs_avatar_url_stored check (
    avatar_url is null
    or (char_length(avatar_url) <= 500
        and avatar_url ~ '^(https://[a-z0-9-]+\.supabase\.co|http://127\.0\.0\.1:54321)/storage/v1/object/public/')
  );
