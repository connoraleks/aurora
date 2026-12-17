-- The finish moment (Settings > Appearance, web and iPhone): what happens when you finish a
-- book today. A quiet "Finished" stamp pressed on the page, the stamp with confetti, or
-- nothing. Saved on the account like the theme, so every device matches.
--
-- Stamp is the default, so nothing has to be backfilled. An app or a page that hasn't heard
-- of the column never sends it, and the value stays as it was.

alter table public.user_settings
  add column finish_moment text not null default 'stamp',
  add constraint user_settings_finish_moment check (finish_moment in ('stamp', 'confetti', 'none'));

comment on column public.user_settings.finish_moment is
  'Settings > Appearance. What plays when the reader finishes a book today: a stamp, the stamp with confetti, or nothing.';
