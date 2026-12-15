-- A note a friend sent you about a book (a recommendation, or a note waiting at a spot) can
-- be reported. A new enum value has to be committed before anything can use it, so it gets
-- its own migration (as 20270112000100 did for quotes).
alter type public.report_subject add value if not exists 'friend_note';
