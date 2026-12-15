-- Sample content for the App Review demo account, so a reviewer who signs in sees a lived-in
-- app without being in anyone's real club: a library across every status, a series, reading
-- logs, quotes, a shelf of their own, and a club ("App Review Book Club") with a second
-- member, Maya Reed, whose posts they can react to, report and block.
--
-- Not a migration: it is run by hand, once, in the Supabase SQL editor (it needs a role that
-- bypasses RLS). It refuses to run twice; cleanup.sql removes exactly what it added. Every
-- book is in the public domain, so the quotes are too, and each has a free ebook the
-- reviewer can add and open in the iPhone reader.
--
-- The demo account is matched by a hash of its sign-in email, so the address isn't written
-- here. Maya Reed can't be signed in to (no password, an address nobody receives, banned
-- from sign-in) and isn't onboarded, which keeps it out of people search.

begin;

do $seed$
declare
  c_reviewer_hash constant text := 'c9c504e5b8c088b3c2c58c07c945ae05b63178672636faa27ba2fcb9c5d0ef29';
  c_marker        constant text := 'app-review-sample';
  c_buddy         constant uuid := '7ed36320-d979-4b33-8055-653b526477ea';
  c_buddy_email   constant text := 'review-buddy@bookworms.live';
  c_club          constant uuid := '8e6cc6fe-3917-4f19-9153-ad4ae5c4dd42';
  c_shelf         constant uuid := '711d100c-0dfb-43e6-b0ae-bbc8094bb09a';
  c_quote_pride   constant uuid := '0233843c-f5bd-4749-a626-781200c22543';
  c_quote_frank   constant uuid := '2a682605-c8b4-4d19-b668-a244bf3572e3';
  c_quote_dracula constant uuid := '662ac7cf-6681-432f-b87e-034495f7077d';
  c_quote_eyre    constant uuid := 'b4023c36-a027-433d-ad01-ab152b94a625';

  v_me uuid;
  v_now timestamptz := now();
  v_user jsonb;
  v_columns text;
  v_book record;
  v_entry uuid;
  v_club_dracula uuid;
  v_club_frank uuid;
  v_comment uuid;
  v_first uuid;
  v_poll uuid;
  v_meeting uuid;
  v_event bigint;
begin
  select u.id into v_me
  from auth.users u join public.profiles p on p.id = u.id
  where encode(sha256(convert_to(lower(trim(u.email::text)), 'UTF8')), 'hex') = c_reviewer_hash;
  if v_me is null then
    raise exception 'The App Review demo account was not found.';
  end if;
  if exists (select 1 from public.clubs where id = c_club)
     or exists (select 1 from auth.users where id = c_buddy or email = c_buddy_email)
     or exists (select 1 from public.user_books where user_id = v_me and external_id = c_marker) then
    raise exception 'The sample content is already there. Run cleanup.sql first.';
  end if;

  -- -------------------------------------------------------------------------
  -- Maya Reed. Only the columns this database's auth.users has are written,
  -- so the same script runs on Supabase and on the test shim.
  -- -------------------------------------------------------------------------
  v_user := jsonb_build_object(
    'instance_id', '00000000-0000-0000-0000-000000000000',
    'id', c_buddy,
    'aud', 'authenticated',
    'role', 'authenticated',
    'email', c_buddy_email,
    'email_confirmed_at', v_now,
    'raw_app_meta_data', jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email')),
    'raw_user_meta_data', jsonb_build_object('username', 'maya_reed', 'full_name', 'Maya Reed'),
    'created_at', v_now - interval '9 days',
    'updated_at', v_now,
    -- The auth server can't read these as NULL.
    'confirmation_token', '',
    'recovery_token', '',
    'email_change_token_new', '',
    'email_change', '',
    'banned_until', '2999-01-01T00:00:00Z'
  );
  select string_agg(quote_ident(c.column_name), ', ' order by c.ordinal_position) into v_columns
  from information_schema.columns c
  where c.table_schema = 'auth' and c.table_name = 'users' and v_user ? c.column_name;
  execute format(
    'insert into auth.users (%1$s) select %1$s from jsonb_populate_record(null::auth.users, $1)', v_columns
  ) using v_user;

  update public.profiles
  set bio = 'A sample member of the App Review Book Club.'
  where id = c_buddy;

  -- Nothing is ever pushed or emailed to an address nobody reads.
  insert into public.user_settings (user_id, notify)
  values (c_buddy, '{
    "replies": {"push": false, "email": false},
    "discussion": {"push": false, "email": false},
    "meetings": {"push": false, "email": false},
    "clubs": {"push": false, "email": false},
    "friends": {"push": false, "email": false},
    "cheers": {"push": false, "email": false}
  }'::jsonb)
  on conflict (user_id) do update set notify = excluded.notify;

  -- -------------------------------------------------------------------------
  -- Books, as Open Library lists them (the same rows a search in the app saves).
  -- -------------------------------------------------------------------------
  create temporary table _sample_books (
    key text primary key, title text, author text, work text, cover int, year int, pages int, book_id uuid
  ) on commit drop;
  insert into _sample_books (key, title, author, work, cover, year, pages) values
    ('dracula',    'Dracula',                           'Bram Stoker',            'OL85892W',   15266774, 1897, 384),
    ('pride',      'Pride and Prejudice',               'Jane Austen',            'OL66554W',   14534721, 1813, 351),
    ('frank',      'Frankenstein',                      'Mary Shelley',           'OL450063W',  12356249, 1818, 240),
    ('scarlet',    'A Study in Scarlet',                'Arthur Conan Doyle',     'OL262496W',  13405534, 1887, 162),
    ('sign',       'The Sign of the Four',              'Arthur Conan Doyle',     'OL262438W',  9247987,  1890, 156),
    ('hound',      'The Hound of the Baskervilles',     'Arthur Conan Doyle',     'OL262454W',  8063264,  1902, 207),
    ('adventures', 'The Adventures of Sherlock Holmes', 'Arthur Conan Doyle',     'OL262421W',  6717853,  1892, 308),
    ('time',       'The Time Machine',                  'H. G. Wells',            'OL52267W',   9009316,  1895, 120),
    ('worlds',     'The War of the Worlds',             'H. G. Wells',            'OL52114W',   36314,    1898, 206),
    ('treasure',   'Treasure Island',                   'Robert Louis Stevenson', 'OL24034W',   13859660, 1883, 248),
    ('eyre',       'Jane Eyre',                         'Charlotte Brontë',       'OL1095427W', 8235363,  1847, 480),
    ('wuthering',  'Wuthering Heights',                 'Emily Brontë',           'OL21177W',   12818862, 1847, 318),
    ('dorian',     'The Picture of Dorian Gray',        'Oscar Wilde',            'OL8193416W', 15156805, 1890, 246),
    ('moby',       'Moby Dick',                         'Herman Melville',        'OL102749W',  10544254, 1851, 450);

  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_me, 'role', 'authenticated')::text, true);
  for v_book in select * from _sample_books loop
    update _sample_books
    set book_id = public.upsert_book(
      p_title => v_book.title,
      p_authors => array[v_book.author],
      p_cover_url => 'https://covers.openlibrary.org/b/id/' || v_book.cover || '-L.jpg',
      p_published_year => v_book.year,
      p_page_count => v_book.pages,
      p_open_library_id => v_book.work
    )
    where key = v_book.key;
  end loop;

  -- -------------------------------------------------------------------------
  -- The reviewer's library. A book already on their shelf is left as it is.
  -- -------------------------------------------------------------------------
  create temporary table _sample_shelf (
    key text primary key, status public.shelf_status, format public.reading_format, genre text,
    started int, finished int, rating smallint, review text, moods text[], pace public.book_pace,
    series_position numeric
  ) on commit drop;
  -- started / finished: days ago.
  insert into _sample_shelf values
    ('eyre',       'finished',     'ebook',    'classics',        425, 410, 9,
      'Jane is the reason to read this. Stubborn, funny and completely herself from the first chapter.',
      '{emotional,reflective}', 'slow', null),
    ('treasure',   'finished',     'physical', 'adventure',       397, 390, 8, null, '{adventurous,lighthearted}', 'fast', null),
    ('time',       'finished',     'ebook',    'science-fiction', 383, 380, 7, null, '{reflective,dark}', 'fast', null),
    ('pride',      'finished',     'physical', 'romance',         330, 318, 10,
      'Sharper and funnier than I expected. The letter in the middle turns the whole book around.',
      '{funny,hopeful,emotional}', 'medium', null),
    ('scarlet',    'finished',     'ebook',    'mystery',         205, 200, 8, null, '{mysterious}', 'fast', 1),
    ('sign',       'finished',     'ebook',    'mystery',         175, 170, 7, null, '{mysterious,adventurous}', 'fast', 2),
    ('adventures', 'want_to_read', null,       'mystery',         null, null, null, null, '{}', null, 3),
    ('worlds',     'want_to_read', null,       'science-fiction', null, null, null, null, '{}', null, null),
    ('wuthering',  'want_to_read', null,       'classics',        null, null, null, null, '{}', null, null);

  insert into public.user_books (
    user_id, book_id, status, format, total_pages, started_on, finished_on, rating, review, moods, pace,
    own_genre, own_series_name, own_series_position, source, external_id, created_at
  )
  select
    v_me, b.book_id, s.status, s.format, b.pages,
    (v_now - make_interval(days => s.started))::date,
    (v_now - make_interval(days => s.finished))::date,
    s.rating, s.review, s.moods, s.pace, s.genre,
    case when s.series_position is not null then 'Sherlock Holmes' end, s.series_position,
    'manual', c_marker, v_now - make_interval(days => coalesce(s.started, 30))
  from _sample_shelf s join _sample_books b using (key)
  on conflict (user_id, book_id) do nothing;

  -- Books with a reading log. Each row: the book, days ago, and the page reached.
  create temporary table _sample_logs (
    key text, reader uuid, days_ago numeric, page int, chapter text, note text
  ) on commit drop;
  insert into _sample_logs values
    ('moby',   v_me, 250, 40,  null, null),
    ('moby',   v_me, 246, 78,  null, null),
    ('moby',   v_me, 241, 104, null, 'The whale chapters are beating me.'),
    ('frank',  v_me, 75,  36,  null, null),
    ('frank',  v_me, 72,  88,  null, null),
    ('frank',  v_me, 68,  141, 'Chapter 12', null),
    ('frank',  v_me, 64,  197, null, null),
    ('frank',  v_me, 60,  240, null, 'Finished on the train. That ending.'),
    ('hound',  v_me, 44,  52,  null, null),
    ('hound',  v_me, 41,  110, null, null),
    ('hound',  v_me, 38,  163, null, null),
    ('hound',  v_me, 35,  207, null, null),
    ('dorian', v_me, 20,  15,  null, null),
    ('dorian', v_me, 16,  30,  null, null),
    ('dorian', v_me, 12,  44,  'Chapter 3', null),
    ('dracula', v_me, 8.2, 22,  'Chapter 2', null),
    ('dracula', v_me, 7.2, 41,  null, null),
    ('dracula', v_me, 6.2, 58,  'Chapter 4', null),
    ('dracula', v_me, 5.2, 80,  null, null),
    ('dracula', v_me, 4.2, 97,  null, null),
    ('dracula', v_me, 3.2, 118, 'Chapter 8', null),
    ('dracula', v_me, 2.2, 134, null, null),
    ('dracula', v_me, 1.2, 149, null, null),
    ('dracula', v_me, 0.2, 161, 'Chapter 10', 'Van Helsing has arrived.'),
    ('pride',   c_buddy, 120, 351, null, null),
    ('frank',   c_buddy, 70,  120, null, null),
    ('frank',   c_buddy, 63,  240, null, null),
    ('worlds',  c_buddy, 5,   62,  null, null),
    ('dracula', c_buddy, 8.5, 60,  null, null),
    ('dracula', c_buddy, 6.5, 120, 'Chapter 8', null),
    ('dracula', c_buddy, 3.5, 190, null, null),
    ('dracula', c_buddy, 1.5, 234, 'Chapter 14', null);

  -- Shelf entries for the logged books, the main book (Dracula) started last.
  for v_book in
    select b.key, b.book_id, b.pages, r.reader, min(l.days_ago) as latest, max(l.days_ago) as earliest,
      case b.key
        when 'frank' then 'horror' when 'hound' then 'mystery' when 'dracula' then 'horror'
        when 'worlds' then 'science-fiction' when 'pride' then 'romance' else 'classics'
      end as genre
    from _sample_books b
    join (select distinct key, reader from _sample_logs) r using (key)
    join _sample_logs l on l.key = b.key and l.reader = r.reader
    group by b.key, b.book_id, b.pages, r.reader
    order by r.reader = v_me, min(l.days_ago) desc
  loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_book.reader, 'role', 'authenticated')::text, true);
    v_entry := null;
    insert into public.user_books (
      user_id, book_id, status, format, total_pages, started_on, own_genre,
      own_series_name, own_series_position, source, external_id, created_at
    )
    values (
      v_book.reader, v_book.book_id, 'reading',
      case when v_book.key in ('dracula', 'frank') then 'ebook' else 'physical' end::public.reading_format,
      v_book.pages, (v_now - make_interval(secs => v_book.earliest * 86400))::date, v_book.genre,
      case when v_book.key = 'hound' then 'Sherlock Holmes' end,
      case when v_book.key = 'hound' then 5 end,
      'manual', c_marker, v_now - make_interval(secs => v_book.earliest * 86400)
    )
    on conflict (user_id, book_id) do nothing
    returning id into v_entry;
    continue when v_entry is null;

    insert into public.progress_events (user_book_id, format, percent, page, chapter_label, note, source, created_at)
    select
      v_entry,
      case when v_book.key in ('dracula', 'frank') then 'ebook' else 'physical' end::public.reading_format,
      round(least(100, l.page * 100.0 / v_book.pages), 1), l.page, l.chapter, l.note, 'manual',
      v_now - make_interval(secs => l.days_ago * 86400)
    from _sample_logs l
    where l.key = v_book.key and l.reader = v_book.reader
    order by l.days_ago desc;

    -- Last active when the last log says, not when this script ran.
    update public.user_books
    set last_active_at = v_now - make_interval(secs => v_book.latest * 86400)
    where id = v_entry;
  end loop;

  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_me, 'role', 'authenticated')::text, true);
  update public.user_books ub
  set status = 'did_not_finish'
  from _sample_books b
  where b.key = 'moby' and ub.book_id = b.book_id and ub.user_id = v_me and ub.external_id = c_marker;

  update public.user_books ub
  set rating = x.rating, review = x.review, moods = x.moods, pace = x.pace
  from (values
    ('frank', 9::smallint, 'Nothing like the films. The creature tells his own story and it is the best part of the book.',
      '{dark,emotional,reflective}'::text[], 'medium'::public.book_pace),
    ('hound', 10::smallint, 'The moor does half the work. My favorite Holmes so far.',
      '{mysterious,tense}'::text[], 'fast'::public.book_pace)
  ) as x(key, rating, review, moods, pace)
  join _sample_books b on b.key = x.key
  where ub.book_id = b.book_id and ub.user_id = v_me and ub.external_id = c_marker;

  select ub.id into v_entry
  from public.user_books ub join _sample_books b on b.book_id = ub.book_id
  where b.key = 'dracula' and ub.user_id = v_me and ub.status = 'reading';
  if v_entry is not null then
    perform app.reading_to_front(v_me, v_entry);
  end if;

  perform set_config('request.jwt.claims', jsonb_build_object('sub', c_buddy, 'role', 'authenticated')::text, true);
  update public.user_books ub
  set rating = x.rating, review = x.review
  from (values
    ('frank', 9::smallint, 'I came for the monster and stayed for the arguments about who the monster is.'),
    ('pride', 8::smallint, null)
  ) as x(key, rating, review)
  join _sample_books b on b.key = x.key
  where ub.book_id = b.book_id and ub.user_id = c_buddy;

  -- -------------------------------------------------------------------------
  -- The reviewer's goal, shelf and quotes.
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_me, 'role', 'authenticated')::text, true);

  insert into public.reading_goals (user_id, year, books)
  values (v_me, extract(year from v_now)::int, 6)
  on conflict (user_id, year) do nothing;

  if not exists (select 1 from public.collections where user_id = v_me and lower(btrim(name)) = 'gothic nights') then
    insert into public.collections (id, user_id, name, description)
    values (c_shelf, v_me, 'Gothic nights', 'Storms, old houses and things that go bump.');
    insert into public.collection_books (collection_id, user_book_id, position)
    select c_shelf, ub.id, row_number() over (order by b.year)
    from public.user_books ub join _sample_books b on b.book_id = ub.book_id
    where ub.user_id = v_me and b.key in ('dracula', 'frank', 'dorian', 'eyre', 'wuthering');
  end if;

  insert into public.quotes (id, user_id, book_id, body, note, percent, place_label, visibility, pinned_at, source, created_at)
  select q.id, v_me, b.book_id, q.body, q.note, q.percent, q.place, q.visibility,
    case when q.pinned then v_now - make_interval(days => q.days_ago) end, 'manual',
    v_now - make_interval(days => q.days_ago)
  from (values
    (c_quote_pride, 'pride',
      'It is a truth universally acknowledged, that a single man in possession of a good fortune, must be in want of a wife.',
      'Still the best opening line there is.', 1, 'Chapter 1', 'shelf', true, 320),
    (c_quote_frank, 'frank',
      'Beware; for I am fearless, and therefore powerful.',
      null, 70, 'Chapter 20', 'shelf', true, 62),
    (c_quote_dracula, 'dracula',
      'We learn from failure, not from success!',
      'Van Helsing, being right as usual.', 30, 'Chapter 10', 'shelf', false, 1),
    (c_quote_eyre, 'eyre',
      'I am no bird; and no net ensnares me: I am a free human being with an independent will, which I now exert to leave you.',
      null, 55, 'Chapter 23', 'private', false, 412)
  ) as q(id, key, body, note, percent, place, visibility, pinned, days_ago)
  join _sample_books b on b.key = q.key
  where exists (select 1 from public.user_books ub where ub.user_id = v_me and ub.book_id = b.book_id);

  -- Art chosen for these copies: the catalog's own cover is a plain cloth binding (Pride and
  -- Prejudice, Dorian Gray) or misspells the author (Dracula).
  update public.user_books ub
  set cover_url = 'https://covers.openlibrary.org/b/id/' || b.cover || '-L.jpg'
  from _sample_books b
  where b.key in ('pride', 'dorian', 'dracula') and ub.book_id = b.book_id and ub.external_id = c_marker;

  -- -------------------------------------------------------------------------
  -- The club. Set up by the reviewer before Maya Reed joins.
  -- -------------------------------------------------------------------------
  insert into public.clubs (id, name, description, created_by, created_at)
  values (
    c_club, 'App Review Book Club',
    'A sample club for trying Book Worms: one book at a time, comments that stay hidden until you reach them, a vote on what comes next and a meeting to talk it over.',
    v_me, v_now - interval '80 days'
  );
  -- The owner joined when the club began, so the sample comments count as new on Home.
  update public.club_memberships
  set joined_at = v_now - interval '80 days'
  where club_id = c_club and user_id = v_me;

  insert into public.club_books (club_id, book_id, status, start_on, finish_by, added_by, created_at)
  select c_club, b.book_id, 'finished', (v_now - interval '78 days')::date, (v_now - interval '58 days')::date,
    v_me, v_now - interval '79 days'
  from _sample_books b where b.key = 'frank'
  returning id into v_club_frank;

  insert into public.club_books (club_id, book_id, status, start_on, finish_by, added_by, created_at)
  select c_club, b.book_id, 'current', (v_now - interval '9 days')::date, (v_now + interval '30 days')::date,
    v_me, v_now - interval '10 days'
  from _sample_books b where b.key = 'dracula'
  returning id into v_club_dracula;

  insert into public.meetings (club_id, club_book_id, title, starts_at, ends_at, timezone, location, notes, created_by)
  values (
    c_club, v_club_dracula, 'Dracula: the halfway point',
    (date_trunc('day', v_now at time zone 'America/New_York') + interval '21 days 19 hours') at time zone 'America/New_York',
    (date_trunc('day', v_now at time zone 'America/New_York') + interval '21 days 20 hours') at time zone 'America/New_York',
    'America/New_York', 'Video call',
    'We will talk about everything up to the end of chapter 14. Bring one passage you marked.', v_me
  )
  returning id into v_meeting;
  insert into public.meeting_rsvps (meeting_id, user_id, response) values (v_meeting, v_me, 'going');

  v_poll := public.create_poll(
    c_club, 'What should we read after Dracula?',
    array['The War of the Worlds', 'The Picture of Dorian Gray', 'Wuthering Heights']
  );

  insert into public.club_memberships (club_id, user_id, role, joined_at)
  values (c_club, c_buddy, 'member', v_now - interval '79 days');

  insert into public.friendships (requester_id, addressee_id, status, created_at, responded_at)
  values (c_buddy, v_me, 'accepted', v_now - interval '79 days', v_now - interval '79 days');

  -- -------------------------------------------------------------------------
  -- Discussion. Maya Reed is further into Dracula than the reviewer, so one
  -- of their comments stays hidden until the reviewer reads that far.
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', jsonb_build_object('sub', c_buddy, 'role', 'authenticated')::text, true);
  insert into public.meeting_rsvps (meeting_id, user_id, response) values (v_meeting, c_buddy, 'going');
  insert into public.poll_votes (poll_id, option_id)
  select v_poll, o.id from public.poll_options o where o.poll_id = v_poll and o.position = 0;

  insert into public.comments (club_book_id, body, anchor_percent, anchor_label, created_at)
  values (v_club_frank,
    'The creature''s own chapters are the heart of the book for me. I didn''t expect to feel for him this much.',
    45, 'Chapter 11', v_now - interval '66 days')
  returning id into v_first;

  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_me, 'role', 'authenticated')::text, true);
  insert into public.comments (club_book_id, parent_id, body, anchor_percent, anchor_label, created_at)
  values (v_club_frank, v_first,
    'Agreed. Victor never once takes responsibility, and that gets harder to forgive the further you go.',
    45, 'Chapter 11', v_now - interval '65 days');
  insert into public.comment_reactions (comment_id, kind) values (v_first, 'same');

  insert into public.comments (club_book_id, body, anchor_percent, anchor_label, created_at)
  values (v_club_dracula,
    'Jonathan''s journal is such a good way in. The coach ride at night had me hooked.',
    6, 'Chapter 2', v_now - interval '8 days')
  returning id into v_first;

  perform set_config('request.jwt.claims', jsonb_build_object('sub', c_buddy, 'role', 'authenticated')::text, true);
  insert into public.comments (club_book_id, parent_id, body, anchor_percent, anchor_label, created_at)
  values (v_club_dracula, v_first,
    'Same here. The driver who keeps appearing and disappearing was the first thing that really unsettled me.',
    6, 'Chapter 2', v_now - interval '7 days 20 hours');
  insert into public.comment_reactions (comment_id, kind) values (v_first, 'love');

  insert into public.comments (club_book_id, body, anchor_percent, anchor_label, created_at)
  values (v_club_dracula,
    'The switch to Mina and Lucy''s letters was a surprise. Much lighter, and I like hearing other voices.',
    17, 'Chapter 5', v_now - interval '6 days')
  returning id into v_comment;

  insert into public.comments (club_book_id, body, anchor_percent, anchor_label, created_at)
  values (v_club_dracula,
    'No spoilers above this line, but chapter 13 changes how I read everything before it.',
    58, 'Chapter 13', v_now - interval '1 day 12 hours');

  -- A cheer for the reviewer's latest log, when their privacy setting lets Maya Reed see it.
  begin
    select e.id into v_event
    from public.progress_events e join _sample_books b on b.book_id = e.book_id
    where e.user_id = v_me and b.key = 'dracula'
    order by e.created_at desc limit 1;
    if v_event is not null then
      insert into public.cheers (progress_event_id, emoji) values (v_event, 'clap');
    end if;
  exception when others then
    null;
  end;

  insert into public.quotes (user_id, book_id, body, percent, place_label, visibility, source, created_at)
  select c_buddy, b.book_id, 'Nothing is so painful to the human mind as a great and sudden change.',
    88, 'Chapter 23', 'shelf', 'manual', v_now - interval '63 days'
  from _sample_books b where b.key = 'frank';

  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_me, 'role', 'authenticated')::text, true);
  insert into public.comment_reactions (comment_id, kind) values (v_comment, 'love');
  insert into public.comments (club_book_id, body, anchor_percent, anchor_label, created_at)
  values (v_club_dracula,
    'Whitby is my favorite part so far. The storm and the ship coming in felt like a film.',
    33, 'Chapter 7', v_now - interval '2 days');

  -- -------------------------------------------------------------------------
  -- Notifications: the reviewer keeps theirs in the app (unread), but nothing
  -- written here is pushed or emailed to anyone.
  -- -------------------------------------------------------------------------
  update public.notifications
  set delivered_at = v_now
  where user_id in (v_me, c_buddy) and delivered_at is null and created_at >= v_now;
  update public.notifications set read_at = v_now where user_id = c_buddy and read_at is null;

  perform set_config('request.jwt.claims', '', true);
end
$seed$;

select
  (select count(*) from public.user_books
    where external_id = 'app-review-sample' and user_id <> '7ed36320-d979-4b33-8055-653b526477ea') as reviewer_books,
  (select count(*) from public.progress_events e join public.user_books ub on ub.id = e.user_book_id
    where ub.external_id = 'app-review-sample' and ub.user_id <> '7ed36320-d979-4b33-8055-653b526477ea') as reviewer_logs,
  (select count(*) from public.club_memberships where club_id = '8e6cc6fe-3917-4f19-9153-ad4ae5c4dd42') as club_members,
  (select count(*) from public.comments where club_id = '8e6cc6fe-3917-4f19-9153-ad4ae5c4dd42') as club_comments,
  (select count(*) from public.quotes where id in (
    '0233843c-f5bd-4749-a626-781200c22543', '2a682605-c8b4-4d19-b668-a244bf3572e3',
    '662ac7cf-6681-432f-b87e-034495f7077d', 'b4023c36-a027-433d-ad01-ab152b94a625')) as reviewer_quotes;

commit;
