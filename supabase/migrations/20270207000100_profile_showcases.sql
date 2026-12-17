-- Profile showcases and favorites (thread "Build profile showcases and favorites", 2026-12-17).
-- Your page becomes yours to arrange:
--   * the order of its panels, and which ones are hidden;
--   * favorite authors and series (favorite genres already live on profiles);
--   * up to three questions from a fixed list, each with a one-line answer;
--   * one featured review and one featured shelf.
--
-- Everything is more of profile_pages, so it stays readable only by its owner; everyone else
-- reads it through profile_space(). The featured review and shelf follow the library's privacy
-- (app.can_see_reader), like the Top 8. Favorites and answers are words the owner typed for
-- their page, shown like the bio. Hiding a panel is layout only: who can see what is still
-- decided by the privacy settings.

alter table public.profile_pages
  add column panel_order text[] not null default '{}',
  add column panels_hidden text[] not null default '{}',
  add column favorite_authors text[] not null default '{}',
  add column favorite_series text[] not null default '{}',
  add column prompts jsonb not null default '[]'::jsonb,
  -- The review lives on your copy of the book (user_books), so that is what's featured. (Not
  -- a second link to books: profile_pages has one, and apps read the theme book through it.)
  add column featured_review_id uuid references public.user_books (id) on delete set null,
  add column featured_collection_id uuid references public.collections (id) on delete set null,
  add constraint profile_pages_panel_order check (
    panel_order <@ array['theme_book', 'top_books', 'favorites', 'prompts', 'reading', 'achievements', 'review', 'shelf', 'bookcase', 'quotes', 'guestbook']::text[]
  ),
  add constraint profile_pages_panels_hidden check (
    panels_hidden <@ array['theme_book', 'top_books', 'favorites', 'prompts', 'reading', 'achievements', 'review', 'shelf', 'bookcase', 'quotes', 'guestbook']::text[]
  ),
  add constraint profile_pages_favorite_authors check (cardinality(favorite_authors) <= 5),
  add constraint profile_pages_favorite_series check (cardinality(favorite_series) <= 5),
  add constraint profile_pages_prompts_shape check (jsonb_typeof(prompts) = 'array' and jsonb_array_length(prompts) <= 3);

-- Names as typed, tidied: spaces folded, blanks dropped, one of each (whatever the capitals).
create function app.tidy_names(p_names text[])
returns text[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(name order by first_at), '{}')
  from (
    select (array_agg(name order by n))[1] as name, min(n) as first_at
    from (
      select btrim(regexp_replace(raw, '\s+', ' ', 'g')) as name, n
      from unnest(coalesce(p_names, '{}')) with ordinality as t (raw, n)
      where raw is not null
    ) cleaned
    where name <> ''
    group by lower(name)
  ) d;
$$;

-- An ordered list of keys with repeats dropped (the first one stays).
create function app.unique_keys(p_keys text[])
returns text[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(key order by first_at), '{}')
  from (
    select key, min(n) as first_at
    from unnest(coalesce(p_keys, '{}')) with ordinality as t (key, n)
    where key is not null
    group by key
  ) d;
$$;

-- Same as before (tidy the text, date the status line), plus the showcase fields: tidy the
-- names and keys, and check what a CHECK can't loop over.
create or replace function app.profile_pages_fill()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_prompts jsonb := '[]'::jsonb;
  v_item jsonb;
  v_key text;
  v_answer text;
  v_seen text[] := '{}';
begin
  new.status_text := nullif(btrim(regexp_replace(coalesce(new.status_text, ''), '\s+', ' ', 'g')), '');
  new.theme_note := nullif(btrim(coalesce(new.theme_note, '')), '');
  if new.status_text is null then
    new.status_set_at := null;
    new.status_pinned := false;
  elsif tg_op = 'INSERT' or new.status_text is distinct from old.status_text then
    new.status_set_at := now();
  else
    new.status_set_at := old.status_set_at;
  end if;

  new.panel_order := app.unique_keys(new.panel_order);
  new.panels_hidden := app.unique_keys(new.panels_hidden);
  new.favorite_authors := app.tidy_names(new.favorite_authors);
  new.favorite_series := app.tidy_names(new.favorite_series);
  if exists (select 1 from unnest(new.favorite_authors || new.favorite_series) n where char_length(n) > 60) then
    raise exception 'Each favorite must be 60 characters or fewer' using errcode = '23514';
  end if;

  -- Questions: known keys, one of each, an answer of 1 to 140 characters. Blank answers are dropped.
  for v_item in select * from jsonb_array_elements(coalesce(new.prompts, '[]'::jsonb)) loop
    v_key := v_item ->> 'key';
    v_answer := btrim(regexp_replace(coalesce(v_item ->> 'answer', ''), '\s+', ' ', 'g'));
    if v_key is null or v_key not in (
      'comfort_read', 'gift', 'changed_me', 'hot_take', 'underrated', 'reread',
      'cried', 'up_late', 'character', 'where', 'snack', 'next'
    ) then
      raise exception 'Unknown question' using errcode = '23514';
    end if;
    if v_answer = '' or v_key = any (v_seen) then
      continue;
    end if;
    if char_length(v_answer) > 140 then
      raise exception 'Each answer must be 140 characters or fewer' using errcode = '23514';
    end if;
    v_seen := v_seen || v_key;
    v_prompts := v_prompts || jsonb_build_object('key', v_key, 'answer', v_answer);
  end loop;
  new.prompts := v_prompts;

  -- The featured review and shelf must be your own.
  if new.featured_review_id is not null and not exists (
    select 1 from public.user_books ub where ub.id = new.featured_review_id and ub.user_id = new.user_id
  ) then
    raise exception 'Pick one of your own reviews' using errcode = '23514';
  end if;
  if new.featured_collection_id is not null and not exists (
    select 1 from public.collections c where c.id = new.featured_collection_id and c.user_id = new.user_id
  ) then
    raise exception 'Pick one of your own shelves' using errcode = '23514';
  end if;

  new.updated_at := now();
  return new;
end;
$$;

/**
 * Someone's page: status line (while it's fresh or pinned), theme, Top 8 and theme book, and
 * now how they arranged it, their favorites, their answers, and a featured review and shelf.
 * Nothing across a block; no books, review or shelf for people who can't see their library.
 * Same as 20270202000100_app_wide_theme.sql, plus the showcase fields.
 */
create or replace function public.profile_space(p_user uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_page public.profile_pages;
  v_books boolean;
begin
  if v_me is null or p_user is null then
    return null;
  end if;
  if p_user <> v_me and app.is_blocked_pair(v_me, p_user) then
    return null;
  end if;
  if not exists (select 1 from public.profiles where id = p_user) then
    return null;
  end if;
  select * into v_page from public.profile_pages where user_id = p_user;
  v_books := app.can_see_reader(p_user);
  return jsonb_build_object(
    'status', case
      when v_page.status_text is not null and (v_page.status_pinned or v_page.status_set_at > now() - interval '7 days')
        then jsonb_build_object('text', v_page.status_text, 'set_at', v_page.status_set_at, 'pinned', v_page.status_pinned)
    end,
    'theme', jsonb_build_object(
      'backdrop', coalesce(v_page.backdrop, 'glow'),
      'accent', coalesce(v_page.accent, 'cream'),
      'font', coalesce(v_page.heading_font, 'serif'),
      'accent_color', v_page.accent_color,
      'backdrop_color', v_page.backdrop_color
    ),
    'shows_books', v_books,
    'top_books', case when v_books then coalesce((
      select jsonb_agg(app.profile_book_json(p_user, t.book_id) order by t.position)
      from public.top_books t where t.user_id = p_user
    ), '[]'::jsonb) else '[]'::jsonb end,
    'theme_book', case when v_books and v_page.theme_book_id is not null
      then app.profile_book_json(p_user, v_page.theme_book_id) || jsonb_build_object('note', v_page.theme_note)
    end,
    'panels', jsonb_build_object(
      'order', to_jsonb(coalesce(v_page.panel_order, '{}')),
      'hidden', to_jsonb(coalesce(v_page.panels_hidden, '{}'))
    ),
    'favorites', jsonb_build_object(
      'authors', to_jsonb(coalesce(v_page.favorite_authors, '{}')),
      'series', to_jsonb(coalesce(v_page.favorite_series, '{}'))
    ),
    'prompts', coalesce(v_page.prompts, '[]'::jsonb),
    -- The review they chose, while it still has words.
    'featured_review', case when v_books and v_page.featured_review_id is not null then (
      select app.profile_book_json(p_user, ub.book_id) || jsonb_build_object(
        'rating', ub.rating,
        'review', ub.review,
        'has_spoilers', ub.review_has_spoilers,
        'reviewed_at', ub.reviewed_at
      )
      from public.user_books ub
      where ub.id = v_page.featured_review_id and ub.user_id = p_user and ub.review is not null
    ) end,
    -- The shelf they chose: its name, how many books, and the first twelve in their order.
    'featured_shelf', case when v_books and v_page.featured_collection_id is not null then (
      select jsonb_build_object(
        'id', c.id,
        'name', c.name,
        'description', c.description,
        'count', (select count(*) from public.collection_books cb where cb.collection_id = c.id),
        'books', coalesce((
          select jsonb_agg(app.profile_book_json(p_user, first.book_id) order by first.position, first.added_at desc)
          from (
            select ub.book_id, cb.position, cb.added_at
            from public.collection_books cb
            join public.user_books ub on ub.id = cb.user_book_id
            where cb.collection_id = c.id
            order by cb.position, cb.added_at desc
            limit 12
          ) first
        ), '[]'::jsonb)
      )
      from public.collections c
      where c.id = v_page.featured_collection_id and c.user_id = p_user
    ) end
  );
end;
$$;

revoke execute on function public.profile_space(uuid) from public, anon;
grant execute on function public.profile_space(uuid) to authenticated;
