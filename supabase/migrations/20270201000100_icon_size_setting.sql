-- Icon size (Settings > Appearance, web and iPhone): standard or large icons in the app's
-- own chrome. Saved on the account like the theme, so every device matches.
--
-- Standard is what everyone has today, so nothing has to be backfilled. An app or a page
-- that hasn't heard of the column never sends it, and the value stays as it was.

alter table public.user_settings
  add column icon_size text not null default 'standard',
  add constraint user_settings_icon_size check (icon_size in ('standard', 'large'));

comment on column public.user_settings.icon_size is
  'Settings > Appearance. Standard or large icons: the iPhone Duo''s tab rail, toolbar buttons and sheet close button; the website''s header buttons.';
