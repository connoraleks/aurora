-- Collected editions know which single issues they reprint, so the app can tell a reader
-- they already have a story: "Collects World War Hulk #1–5 · You've read all 5 as single
-- issues", and "In your World War Hulk HC" on issues a trade on their shelf already covers.
-- Nothing is merged or hidden: issues and trades stay separate entries, and stats are
-- unchanged (single issues never count as books).
--
-- Filled from Metron's "reprints" list when a trade is added from comic search. Readers
-- can't set it directly (books has no insert/update for them); set_comic_collects only
-- fills it once, on a Metron collected edition, with ids that look like Metron ids.

alter table public.books
  add column collects_metron_ids text[],
  add column collects_label text,
  add constraint books_collects_ids_format check (
    collects_metron_ids is null
    or (
      cardinality(collects_metron_ids) between 1 and 300
      and array_to_string(collects_metron_ids, ',') ~ '^[0-9]{1,12}(,[0-9]{1,12})*$'
    )
  ),
  add constraint books_collects_label_length check (collects_label is null or char_length(collects_label) between 1 and 300);

-- "Which trades on my shelf collect these issues?" looks issues up by Metron id.
create index books_collects_metron_ids on public.books using gin (collects_metron_ids) where collects_metron_ids is not null;

create function public.set_comic_collects(p_book uuid, p_metron_ids text[], p_label text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids text[];
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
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

revoke execute on function public.set_comic_collects(uuid, text[], text) from public, anon;
grant execute on function public.set_comic_collects(uuid, text[], text) to authenticated;
