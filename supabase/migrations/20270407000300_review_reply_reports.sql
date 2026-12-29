-- A reply under a friend's review can be reported, like a guestbook note. Added in its own
-- migration because Postgres won't let a new enum value be used in the transaction that adds
-- it; 20270407000400_reviews_friends_answer.sql uses it.
alter type public.report_subject add value if not exists 'review_reply';
