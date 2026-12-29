-- A shared shelf (its name, description and the notes on its books) and a reply under one can
-- be reported. Added in their own migration because Postgres won't let a new enum value be
-- used in the transaction that adds it; 20270408000200_shelves_worth_sharing.sql uses them.
alter type public.report_subject add value if not exists 'shelf';
alter type public.report_subject add value if not exists 'shelf_reply';
