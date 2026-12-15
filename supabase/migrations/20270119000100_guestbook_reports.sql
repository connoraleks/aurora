-- Guestbook notes can be reported like quotes and comments. Added in its own migration
-- because Postgres won't let a new enum value be used in the transaction that adds it;
-- 20270119000200_profile_space.sql uses it.
alter type public.report_subject add value if not exists 'guestbook';
