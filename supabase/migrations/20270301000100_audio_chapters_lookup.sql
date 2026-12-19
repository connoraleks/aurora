-- Audiobook chapter times without anyone asking for them.
--
-- A book's audio chapter list (book_chapters kind 'audio') only existed when a reader picked
-- an Audible edition by hand. Now the website looks it up itself: the full English reading
-- of the same title and author on Audible's public catalog, then that edition's chapter
-- times from Audnexus (src/domain/audible.ts pickAudibleEdition). It does this
--   * right after someone opens the book's page (website or iPhone), when the book is due;
--   * every 20 minutes for books on anyone's shelf, a few at a time (aurora-audio-chapters).
--
--   * books.audio_chapters_checked_at: when the website last looked, found or not, so a book
--     is looked up once (again after 30 days when nothing was found: Audible adds books);
--   * audio_chapters_due(p_book) / audio_chapters_batch(p_limit): the books still to look up;
--   * save_found_audio_chapters(...): stores what was found. A list someone already saved
--     (from Audible or typed in) is never replaced.
-- Only the website's server calls these (service role).

alter table public.books add column audio_chapters_checked_at timestamptz;

create function app.audio_chapters_wanted(b public.books)
returns boolean
language sql
stable
set search_path = ''
as $$
  select b.audio_chapters_source is null
    and b.comic_kind is null
    and (b.audio_chapters_checked_at is null or b.audio_chapters_checked_at < now() - interval '30 days');
$$;

create function public.audio_chapters_due(p_book uuid)
returns table (id uuid, title text, authors text[], audible_asin text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.title, b.authors, b.audible_asin
  from public.books b
  where b.id = p_book and app.audio_chapters_wanted(b);
$$;

-- Books on someone's shelf, never looked up first.
create function public.audio_chapters_batch(p_limit int default 20)
returns table (id uuid, title text, authors text[], audible_asin text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.title, b.authors, b.audible_asin
  from public.books b
  where app.audio_chapters_wanted(b)
    and exists (select 1 from public.user_books ub where ub.book_id = b.id)
  order by b.audio_chapters_checked_at nulls first, b.created_at
  limit least(greatest(coalesce(p_limit, 20), 1), 100);
$$;

-- An empty list means "nothing found": the book is only marked as looked up. Otherwise the
-- list is checked like set_book_chapters checks one (in order, inside the runtime) and saved
-- as the book's audio list, from Audible (source 'audnexus'), unless one exists by now.
create function public.save_found_audio_chapters(p_book uuid, p_chapters jsonb, p_audio_seconds int, p_audible_asin text)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int := 0;
  v_prev numeric := -1;
  v_item jsonb;
  v_start numeric;
  v_asin text := case when p_audible_asin ~ '^[0-9A-Z]{10}$' then p_audible_asin end;
begin
  update public.books set audio_chapters_checked_at = now() where id = p_book;
  if p_chapters is null or jsonb_typeof(p_chapters) <> 'array' or jsonb_array_length(p_chapters) = 0 then
    return 0;
  end if;
  if jsonb_array_length(p_chapters) > 1000 or coalesce(p_audio_seconds, 0) <= 0 then
    raise exception 'chapters need a length and at most 1000 entries' using errcode = '22023';
  end if;
  for v_item in select value from jsonb_array_elements(p_chapters) loop
    v_start := (v_item ->> 'start')::numeric;
    if v_start is null or v_start < v_prev or v_start > p_audio_seconds then
      raise exception 'chapter starts must be in order and inside the audiobook' using errcode = '22023';
    end if;
    v_prev := v_start;
  end loop;

  -- Someone saved a list while we were looking: theirs stays.
  perform 1 from public.books where id = p_book and audio_chapters_source is null for update;
  if not found then
    return 0;
  end if;

  delete from public.book_chapters where book_id = p_book and kind = 'audio';
  insert into public.book_chapters (book_id, kind, idx, title, start_percent, start_seconds)
  select p_book, 'audio', (e.ord - 1)::smallint,
    left(coalesce(nullif(trim(e.value ->> 'title'), ''), 'Chapter ' || e.ord), 200),
    null, round((e.value ->> 'start')::numeric)::int
  from jsonb_array_elements(p_chapters) with ordinality as e(value, ord);
  get diagnostics v_count = row_count;

  update public.books
  set audio_chapters_source = 'audnexus',
      audio_seconds = p_audio_seconds,
      audible_asin = case
        when v_asin is not null and not exists (select 1 from public.books x where x.audible_asin = v_asin and x.id <> p_book)
        then v_asin
        else audible_asin
      end,
      chapters_updated_at = now()
  where id = p_book;
  return v_count;
end;
$$;

revoke execute on function app.audio_chapters_wanted(public.books) from public, anon, authenticated;
revoke execute on function public.audio_chapters_due(uuid) from public, anon, authenticated;
revoke execute on function public.audio_chapters_batch(int) from public, anon, authenticated;
revoke execute on function public.save_found_audio_chapters(uuid, jsonb, int, text) from public, anon, authenticated;
grant execute on function public.audio_chapters_due(uuid) to service_role;
grant execute on function public.audio_chapters_batch(int) to service_role;
grant execute on function public.save_found_audio_chapters(uuid, jsonb, int, text) to service_role;

insert into app.config (key, value)
values ('audio_chapters_url', 'https://bookworms.live/api/v1/books/audio-chapters/catch-up')
on conflict (key) do nothing;

do $$
begin
  perform cron.schedule(
    'aurora-audio-chapters',
    '9,29,49 * * * *',
    $job$select app.call_site_job('audio_chapters_url', '{"source":"db"}'::jsonb, 60000)$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
