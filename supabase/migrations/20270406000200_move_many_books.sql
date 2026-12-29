-- Moving several books at once, with one Undo for all of them.
--
-- The iPhone app asked for each book's undo point and then moved it, so a hundred books took two
-- hundred requests, one after another. The website moved them in one go but had no Undo.
-- move_books() does both in one request: it moves the books and answers with how each stood, and
-- undo_move_books() takes that answer back.

/**
 * Moves the reader's own books to a status, in the order given. Read means read before, on
 * p_finished_on or on a day not known (finish_book_earlier). Answers with [{id, point}], each point
 * as shelf_undo_point gives it, for undo_move_books. A book that is gone, or somebody else's, is
 * left out of the answer.
 */
create function public.move_books(p_user_books uuid[], p_status public.shelf_status, p_finished_on date default null)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id uuid;
  v_point jsonb;
  v_moves jsonb := '[]';
begin
  if coalesce(cardinality(p_user_books), 0) > 500 then
    raise exception 'too many books at once' using errcode = '22023';
  end if;

  -- One by one, each point taken just before its book moves: moving one renumbers the others.
  foreach v_id in array coalesce(p_user_books, '{}') loop
    v_point := public.shelf_undo_point(v_id);
    continue when v_point is null;
    if p_status = 'finished' then
      perform public.finish_book_earlier(v_id, p_finished_on);
    else
      update public.user_books
      set status = p_status,
          finished_on = case when p_status = 'want_to_read' then null else finished_on end
      where id = v_id;
    end if;
    v_moves := v_moves || jsonb_build_object('id', v_id, 'point', v_point);
  end loop;
  return v_moves;
end;
$$;

/** Takes back what move_books did, given its answer: last moved, first back, so each book finds the shelf as it left it. */
create function public.undo_move_books(p_moves jsonb)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_move jsonb;
begin
  for v_move in select m.value from jsonb_array_elements(p_moves) with ordinality m(value, n) order by m.n desc loop
    perform public.undo_shelf_move((v_move ->> 'id')::uuid, v_move -> 'point');
  end loop;
end;
$$;

revoke execute on function public.move_books(uuid[], public.shelf_status, date) from public, anon;
revoke execute on function public.undo_move_books(jsonb) from public, anon;
grant execute on function public.move_books(uuid[], public.shelf_status, date) to authenticated;
grant execute on function public.undo_move_books(jsonb) to authenticated;
