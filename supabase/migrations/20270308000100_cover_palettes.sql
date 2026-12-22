-- Spine colors for the bookcase's Spines view (thread "Draw book spines on shelves",
-- 2026-12-22, Connor's pick C: Reading now face-out, every other book as a spine).
--
-- No book source has spine pictures, so each spine is drawn in its cover's colors: the
-- color covering most of the cover, a distinct one for the bands, and a title color that
-- reads at 4.5:1 or better. The website works them out once per cover (src/lib/spine-colors.ts,
-- rules in src/domain/spines.ts) and keeps them here, so the website and the iPhone app draw
-- the same spine for the same cover, and nobody's phone has to read a cover's pixels.
--
-- A catalog fact like the books table: every signed-in reader may read it, and only the
-- server key writes it (never a function a reader can call). A cover address says nothing
-- about who has the book.

create table public.cover_palettes (
  cover_url text primary key,
  base text,
  accent text,
  ink text,
  -- The cover couldn't be read (gone, not a picture): don't try again until a while later.
  failed boolean not null default false,
  checked_at timestamptz not null default now(),
  constraint cover_palettes_url check (char_length(cover_url) between 8 and 500 and cover_url ~ '^https://'),
  constraint cover_palettes_colors check (
    (failed and base is null and accent is null and ink is null)
    or (not failed and base ~ '^#[0-9a-f]{6}$' and accent ~ '^#[0-9a-f]{6}$' and ink ~ '^#[0-9a-f]{6}$')
  )
);

alter table public.cover_palettes enable row level security;

create policy cover_palettes_read on public.cover_palettes for select to authenticated using (true);

grant select on public.cover_palettes to authenticated;
grant all on public.cover_palettes to service_role;
