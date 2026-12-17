-- Bookplates (thread "Build profile showcases and favorites", personalization idea 5).
-- A small emblem a reader makes for themselves: a frame, an ink, a line drawing and up to
-- three initials. It stands in for a photo, signs guestbook notes and stamps share pictures.
--
-- It lives on profiles, beside the photo it accompanies, so it is read wherever a profile
-- is (profiles RLS: everyone but a blocked pair) and only its owner can change it. Nothing
-- is uploaded: every part comes from a fixed list, checked here.

create function app.is_bookplate(p jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  -- coalesce: a missing part makes a comparison null, and a CHECK lets null through.
  select coalesce(
    jsonb_typeof(p) = 'object'
    and p - array['frame', 'ink', 'motif', 'initials'] = '{}'::jsonb
    and p ->> 'frame' in ('round', 'seal', 'plate')
    and p ->> 'ink' in ('oxblood', 'forest', 'navy', 'plum', 'teal', 'sepia', 'rust', 'charcoal')
    and (
      not p ? 'motif'
      or (jsonb_typeof(p -> 'motif') = 'string' and p ->> 'motif' in (
        'book', 'worm', 'feather', 'coffee', 'glasses', 'flame',
        'cat', 'dog', 'bird', 'rabbit', 'snail', 'turtle',
        'leaf', 'flower', 'tree', 'mountain', 'moon', 'sun',
        'sparkles', 'heart', 'crown', 'key', 'anchor', 'compass',
        'castle', 'swords', 'ghost', 'rocket', 'telescope', 'lighthouse'
      ))
    )
    and (
      not p ? 'initials'
      or (
        jsonb_typeof(p -> 'initials') = 'string'
        -- Capitals and digits only: they print the same on the website, the app and a share picture.
        and p ->> 'initials' ~ '^[A-Z0-9]{1,3}$'
        and p ->> 'initials' not in ('ASS', 'CUM', 'FAG', 'FCK', 'FUC', 'FUK', 'KKK', 'NIG', 'SEX', 'TIT')
      )
    )
    -- Something to print.
    and (p ? 'motif' or p ? 'initials'),
    false
  );
$$;

alter table public.profiles
  add column bookplate jsonb,
  add constraint profiles_bookplate check (bookplate is null or app.is_bookplate(bookplate));

grant update (bookplate) on public.profiles to authenticated;
