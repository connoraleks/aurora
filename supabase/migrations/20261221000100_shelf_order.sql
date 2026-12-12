-- Custom order for a reader's shelves and the books on them (drag to reorder, web + iPhone).
-- Both tables already had a position column (default 0). Books added later keep 0, so they
-- show first until the reader moves them; ties fall back to newest added first.
-- Security invoker: RLS (owner-only update policies) decides what changes.

create function public.reorder_collection_books(p_collection uuid, p_entries uuid[])
returns void
language sql
security invoker
set search_path = ''
as $$
  update public.collection_books cb
  set position = o.ord
  from unnest(p_entries) with ordinality as o(id, ord)
  where cb.collection_id = p_collection and cb.user_book_id = o.id;
$$;

create function public.reorder_collections(p_ids uuid[])
returns void
language sql
security invoker
set search_path = ''
as $$
  update public.collections c
  set position = o.ord
  from unnest(p_ids) with ordinality as o(id, ord)
  where c.id = o.id and c.user_id = (select auth.uid());
$$;

revoke execute on function public.reorder_collection_books(uuid, uuid[]) from public, anon;
revoke execute on function public.reorder_collections(uuid[]) from public, anon;
grant execute on function public.reorder_collection_books(uuid, uuid[]) to authenticated;
grant execute on function public.reorder_collections(uuid[]) to authenticated;
