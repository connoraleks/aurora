-- The Make it yours walkthrough opens by itself once for each reader: right after signing up,
-- or for an older account the next time they come by. signup_answers now also holds when it was
-- opened, so it isn't shown again on another device or after a reinstall. Null: not yet.
-- Private like the rest of the row (own-row policies in 20270205000700).

alter table public.signup_answers add column make_it_yours_seen_at timestamptz;
