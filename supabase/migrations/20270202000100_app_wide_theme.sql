-- Your theme across the whole app (thread "Carry profile themes across the app", 2026-12-16).
-- The profile theme gains custom colors (any accent, any backdrop, as "#rrggbb") and a switch
-- for whether it also colors your own app (on by default; off keeps it to your profile page).
-- Only you see your app themed: friends see your theme on your profile, through
-- profile_space(), which now also sends the custom colors. Readability (nudging a custom accent
-- until it reads at 4.5:1) happens in the apps, src/domain/app-theme.ts and AppTheme.swift.

alter table public.profile_pages
  add column accent_color text,
  add column backdrop_color text,
  add column app_wide boolean not null default true;

alter table public.profile_pages drop constraint profile_pages_backdrop;
alter table public.profile_pages add constraint profile_pages_backdrop
  check (backdrop in ('glow', 'cover', 'library', 'rain', 'night', 'meadow', 'sunset', 'custom'));
alter table public.profile_pages drop constraint profile_pages_accent;
alter table public.profile_pages add constraint profile_pages_accent
  check (accent in ('cream', 'rose', 'amber', 'sage', 'sky', 'lilac', 'custom'));
alter table public.profile_pages add constraint profile_pages_accent_color
  check (accent_color is null or accent_color ~ '^#[0-9a-f]{6}$');
alter table public.profile_pages add constraint profile_pages_backdrop_color
  check (backdrop_color is null or backdrop_color ~ '^#[0-9a-f]{6}$');
-- "custom" needs its color.
alter table public.profile_pages add constraint profile_pages_custom_accent
  check (accent <> 'custom' or accent_color is not null);
alter table public.profile_pages add constraint profile_pages_custom_backdrop
  check (backdrop <> 'custom' or backdrop_color is not null);

/**
 * Someone's page: status line (while it's fresh or pinned), theme, Top 8 and theme book.
 * Nothing across a block; no books for people who can't see their library.
 * Same as 20270119000200_profile_space.sql, plus the theme's custom colors.
 */
create or replace function public.profile_space(p_user uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_page public.profile_pages;
  v_books boolean;
begin
  if v_me is null or p_user is null then
    return null;
  end if;
  if p_user <> v_me and app.is_blocked_pair(v_me, p_user) then
    return null;
  end if;
  if not exists (select 1 from public.profiles where id = p_user) then
    return null;
  end if;
  select * into v_page from public.profile_pages where user_id = p_user;
  v_books := app.can_see_reader(p_user);
  return jsonb_build_object(
    'status', case
      when v_page.status_text is not null and (v_page.status_pinned or v_page.status_set_at > now() - interval '7 days')
        then jsonb_build_object('text', v_page.status_text, 'set_at', v_page.status_set_at, 'pinned', v_page.status_pinned)
    end,
    'theme', jsonb_build_object(
      'backdrop', coalesce(v_page.backdrop, 'glow'),
      'accent', coalesce(v_page.accent, 'cream'),
      'font', coalesce(v_page.heading_font, 'serif'),
      'accent_color', v_page.accent_color,
      'backdrop_color', v_page.backdrop_color
    ),
    'shows_books', v_books,
    'top_books', case when v_books then coalesce((
      select jsonb_agg(app.profile_book_json(p_user, t.book_id) order by t.position)
      from public.top_books t where t.user_id = p_user
    ), '[]'::jsonb) else '[]'::jsonb end,
    'theme_book', case when v_books and v_page.theme_book_id is not null
      then app.profile_book_json(p_user, v_page.theme_book_id) || jsonb_build_object('note', v_page.theme_note)
    end
  );
end;
$$;

revoke execute on function public.profile_space(uuid) from public, anon;
grant execute on function public.profile_space(uuid) to authenticated;
