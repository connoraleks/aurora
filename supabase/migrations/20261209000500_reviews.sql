-- Ratings and reviews, StoryGraph-style: half-star rating (user_books.rating, 1-10 already
-- exists), a short review, moods and pace. One review per shelf entry, visible to whoever
-- can see the reader's shelf (themselves, friends, clubmates), like the rest of the row.

create type public.book_pace as enum ('slow', 'medium', 'fast');

alter table public.user_books
  add column review text,
  add column review_has_spoilers boolean not null default false,
  add column moods text[] not null default '{}',
  add column pace public.book_pace,
  add column reviewed_at timestamptz,
  add constraint user_books_review_length check (review is null or char_length(review) between 1 and 5000),
  add constraint user_books_moods check (
    cardinality(moods) <= 5
    and moods <@ array[
      'adventurous', 'challenging', 'dark', 'emotional', 'funny', 'hopeful', 'informative',
      'inspiring', 'lighthearted', 'mysterious', 'reflective', 'relaxing', 'sad', 'tense'
    ]::text[]
  );

-- Stamp reviewed_at whenever the rating or review changes.
create function app.user_books_reviewed_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (new.rating, new.review, new.moods, new.pace) is distinct from (old.rating, old.review, old.moods, old.pace) then
    new.reviewed_at := case when new.rating is null and new.review is null and new.moods = '{}' and new.pace is null then null else now() end;
  end if;
  return new;
end;
$$;

create trigger user_books_reviewed_at before update on public.user_books
  for each row execute function app.user_books_reviewed_at();

-- user_books already has table-wide select/insert/update/delete grants for authenticated
-- (20261208000700_api_grants.sql), which cover the new columns.
