-- Quotes can be reported like comments, meetings, clubs and people. The value is added in
-- its own migration because Postgres won't let a new enum value be used in the transaction
-- that adds it; 20270111000200_quotes.sql uses it.
alter type public.report_subject add value if not exists 'quote';
