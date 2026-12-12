-- "Looks right" on an imported title match. The match can be a catalog edition whose name is in
-- another script or casing ("Death's end" by 刘慈欣 for the reader's "Death's End" by Cixin Liu).
-- Confirming keeps the match and gives the book the reader's names where the catalog's are worse:
-- same title in other casing, or authors listed only in a non-Latin script.

create function public.confirm_import_match(p_entry uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_book uuid;
  v_original jsonb;
  v_title text;
  v_authors text[];
begin
  select book_id, import_original into v_book, v_original
  from public.user_books where id = p_entry and user_id = auth.uid();
  if v_book is null then
    raise exception 'not your book' using errcode = '42501';
  end if;

  if v_original is not null then
    v_title := nullif(btrim(v_original ->> 'title'), '');
    select coalesce(array_agg(btrim(a)) filter (where btrim(a) <> ''), '{}')
      into v_authors from jsonb_array_elements_text(coalesce(v_original -> 'authors', '[]')) a;

    update public.books b set
      title = case when v_title is not null and lower(b.title) = lower(v_title) then v_title else b.title end,
      authors = case
        when cardinality(v_authors) > 0
          and exists (select 1 from unnest(v_authors) x where x ~ '[A-Za-z]')
          and not exists (select 1 from unnest(b.authors) y where y ~ '[A-Za-z]')
        then v_authors else b.authors end
    where b.id = v_book;
  end if;

  update public.user_books set needs_check = false, import_original = null where id = p_entry;
end;
$$;

revoke execute on function public.confirm_import_match(uuid) from public, anon;
grant execute on function public.confirm_import_match(uuid) to authenticated;

-- Repair the one match already confirmed before this existed (first real import, 2026-12-12).
update public.books set title = 'Death''s End', authors = array['Cixin Liu']
where title = 'Death''s end' and authors = array['刘慈欣'];
