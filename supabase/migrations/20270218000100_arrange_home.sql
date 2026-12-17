-- Arrange Home.
--
-- A reader can put Home's cards in their own order and hide the ones they don't use. It is
-- kept with the account, so the website and the iPhone show the same Home.
--
--   home_order   the cards in the reader's order; empty means the usual order
--   home_hidden  the cards switched off
--
-- The greeting, New for you and the first-day cards aren't on the list: they stay where they
-- are. A card that isn't named in home_order (one added since the reader arranged Home) goes
-- beside the card it usually follows; the apps work that out.

alter table public.user_settings
  add column home_order text[] not null default '{}',
  add column home_hidden text[] not null default '{}',
  add constraint user_settings_home_order check (
    home_order <@ array['league', 'friends', 'current', 'week', 'also', 'clubs', 'next']::text[]
    and cardinality(home_order) <= 7
  ),
  add constraint user_settings_home_hidden check (
    home_hidden <@ array['league', 'friends', 'current', 'week', 'also', 'clubs', 'next']::text[]
    and cardinality(home_hidden) <= 7
  );

comment on column public.user_settings.home_order is
  'Home''s cards in the reader''s order (league, friends, current, week, also, clubs, next); empty = the usual order.';
comment on column public.user_settings.home_hidden is 'Home''s cards the reader switched off.';
