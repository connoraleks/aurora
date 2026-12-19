-- System audit of 2026-12-18, findings 2 and 4.
--
-- 1. Notes to a friend told the sender about an "Only me" shelf. The sender could read their
--    own row, and with it reached_at ("their progress is past this percent") and outcome
--    ("this book is on their shelf"), so a handful of notes at different spots pinned a
--    friend's place in a book they had hidden. Now a sender reads a note's row only while
--    they may see that friend's reading anyway (or share a buddy read of the book, which
--    shares progress in it by design). Everything they sent still comes back through
--    sent_friend_notes(), which leaves those two marks out when the reading is hidden, and
--    they can still take a note back through delete_friend_note(). "Added to their library"
--    is not announced to a sender who can't see the library.
--
-- 2. set_comic_collects let any signed-in reader write a line of shared catalog text. Like
--    the other catalog facts (20270121000100), it is now the server's to call, after it
--    asked Metron itself.

-- ---------------------------------------------------------------------------
-- Notes between friends
-- ---------------------------------------------------------------------------

-- Which row a sender sees no longer depends on what the friend did with it (so a row coming
-- or going says nothing), only on whether the friend's reading is theirs to see. The
-- recipient's half is unchanged.
alter policy friend_notes_select on public.friend_notes
  using (
    (
      author_id = (select auth.uid())
      and (
        recipient_id in (select app.visible_readers())
        or app.shares_buddy_read((select auth.uid()), recipient_id, book_id)
      )
    )
    or (
      recipient_id = (select auth.uid())
      and not app.is_blocked_pair(author_id, recipient_id)
      and (
        kind = 'recommend'
        or reached_at is not null
        or percent <= coalesce((select p.pos from app.my_book_positions() p where p.k = app.book_key(friend_notes.book_id)), -1)
      )
    )
  );

/**
 * Everything the caller sent (optionally about one book), newest first, shaped like the
 * rows the apps read from friend_notes: the note, both people and the book. "They reached
 * it" and "it's in their library" are only filled in while the caller may see that friend's
 * reading; "not for me" is never passed on. Nothing across a block.
 */
create function public.sent_friend_notes(p_book uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(note order by created_at desc), '[]'::jsonb)
  from (
    select f.created_at,
      jsonb_build_object(
        'id', f.id,
        'kind', f.kind,
        'percent', f.percent,
        'body', f.body,
        'created_at', f.created_at,
        'reached_at', case when v.open then f.reached_at end,
        'outcome', case when v.open and f.outcome = 'added' then f.outcome end,
        'author', jsonb_build_object('id', a.id, 'username', a.username, 'display_name', a.display_name, 'avatar_url', a.avatar_url),
        'recipient', jsonb_build_object('id', r.id, 'username', r.username, 'display_name', r.display_name, 'avatar_url', r.avatar_url),
        'book', jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', b.cover_url)
      ) as note
    from public.friend_notes f
    join public.profiles a on a.id = f.author_id
    join public.profiles r on r.id = f.recipient_id
    join public.books b on b.id = f.book_id
    cross join lateral (
      select app.reader_visible_to(f.author_id, f.recipient_id)
        or app.shares_buddy_read(f.author_id, f.recipient_id, f.book_id) as open
    ) v
    where f.author_id = auth.uid()
      and not app.is_blocked_pair(f.author_id, f.recipient_id)
      and (p_book is null or f.book_id = p_book)
    order by f.created_at desc
    limit 100
  ) sent;
$$;

/** Take back a note you sent, or clear one you were sent. */
create function public.delete_friend_note(p_note uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.friend_notes
  where id = p_note and (author_id = auth.uid() or recipient_id = auth.uid());
  return found;
end;
$$;

revoke execute on function public.sent_friend_notes(uuid) from public, anon;
revoke execute on function public.delete_friend_note(uuid) from public, anon;
grant execute on function public.sent_friend_notes(uuid) to authenticated;
grant execute on function public.delete_friend_note(uuid) to authenticated;

/**
 * Same as 20270129000200_friends_and_books.sql, except that the friend who recommended a
 * book is only told it landed in the reader's library when that library is theirs to see.
 */
create or replace function app.friend_notes_on_progress()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pos numeric := case when new.status = 'finished' then 100 else new.progress_percent end;
  v_key text;
  v_title text;
  n record;
begin
  if not exists (select 1 from public.friend_notes f where f.recipient_id = new.user_id
                 and ((f.kind = 'spot' and f.reached_at is null) or (f.kind = 'recommend' and f.outcome is null))) then
    return new;
  end if;
  begin
    v_key := app.book_key(new.book_id);
    select title into v_title from public.books where id = new.book_id;
    for n in
      update public.friend_notes f set reached_at = now()
      where f.recipient_id = new.user_id and f.kind = 'spot' and f.reached_at is null and f.percent <= v_pos
        and (f.book_id = new.book_id or app.book_key(f.book_id) = v_key)
      returning f.id, f.author_id, f.body
    loop
      delete from public.notifications where kind = 'spot_note' and subject_id = n.id and read_at is null;
      perform app.notify(
        new.user_id, 'spot_note_reached', n.author_id, null, n.id,
        jsonb_build_object('book_id', new.book_id, 'book_title', v_title, 'snippet', left(n.body, 140)), null
      );
    end loop;
    if tg_op = 'INSERT' then
      for n in
        update public.friend_notes f set outcome = 'added'
        where f.recipient_id = new.user_id and f.kind = 'recommend' and f.outcome is null
          and (f.book_id = new.book_id or app.book_key(f.book_id) = v_key)
        returning f.id, f.author_id, f.book_id
      loop
        if app.reader_visible_to(n.author_id, new.user_id) or app.shares_buddy_read(n.author_id, new.user_id, n.book_id) then
          perform app.notify(
            n.author_id, 'recommendation_added', new.user_id, null, n.id,
            jsonb_build_object('book_id', new.book_id, 'book_title', v_title), null
          );
        end if;
      end loop;
    end if;
  exception when others then
    raise warning 'friend notes on progress failed: %', sqlerrm;
  end;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Comic collections: the "collects" line is the server's to write
-- ---------------------------------------------------------------------------

-- Same checks as 20270204000100_comic_collects.sql, minus the signed-in reader: the server
-- calls this with its own key after looking the trade up on Metron.
create or replace function public.set_comic_collects(p_book uuid, p_metron_ids text[], p_label text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids text[];
begin
  select array_agg(distinct x) into v_ids from unnest(coalesce(p_metron_ids, '{}')) as x where x ~ '^[0-9]{1,12}$';
  if coalesce(cardinality(v_ids), 0) = 0 or p_label is null or char_length(trim(p_label)) = 0 then
    return false;
  end if;
  update public.books b
  set collects_metron_ids = v_ids[1:300],
      collects_label = left(trim(p_label), 300)
  where b.id = p_book
    and b.collects_metron_ids is null
    and b.metron_id is not null
    and b.comic_kind in ('collected', 'graphic_novel', 'manga');
  return found;
end;
$$;

revoke execute on function public.set_comic_collects(uuid, text[], text) from public, anon, authenticated;
grant execute on function public.set_comic_collects(uuid, text[], text) to service_role;
