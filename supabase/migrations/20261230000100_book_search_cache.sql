-- Saved answers to book searches, shared by everyone, so a search someone already made is
-- answered at once instead of waiting on the outside catalogs (a second or more each time).
-- Holds only public catalog facts (titles, authors, covers, ISBNs) keyed by what was typed.
-- Nothing about who searched. Read and written by the server only (service role); there are
-- no policies, so signed-in clients cannot read or change it.
create table public.book_search_cache (
  key text primary key check (char_length(key) <= 200),
  results jsonb not null,
  fetched_at timestamptz not null default now()
);

alter table public.book_search_cache enable row level security;
revoke all on table public.book_search_cache from anon, authenticated;

create index book_search_cache_fetched_at_idx on public.book_search_cache (fetched_at);
grant all on table public.book_search_cache to service_role;
