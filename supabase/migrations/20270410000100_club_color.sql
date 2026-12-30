-- The club's color, apart from its emblem (thread "Make the club page a place of pride"). A club's
-- page and its card took the emblem's ink; now the owner and admins can pick any color for them,
-- and the emblem and motto keep their own ink. Null is what every club has today: the color
-- matches the emblem.
--
-- It lives on clubs beside the emblem: members read it (clubs_select_member), the owner and
-- admins change it (clubs_update_admin).

alter table public.clubs
  add column color text,
  add constraint clubs_color check (color is null or color ~ '^#[0-9a-f]{6}$');

comment on column public.clubs.color is 'The color of the club''s page and its card, as #rrggbb in lowercase, or null to match the emblem''s ink.';
