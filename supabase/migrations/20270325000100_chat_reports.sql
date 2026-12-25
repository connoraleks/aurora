-- A message can be reported. On its own, because Postgres can't use a new enum value in the
-- same transaction that adds it (the rules for it are in 20270325000300).
alter type public.report_subject add value if not exists 'message';
