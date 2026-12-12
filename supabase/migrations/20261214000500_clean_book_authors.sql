-- Clean up the authors of books already saved.
--
-- Open Library lists a translated book's authors in every script plus any joint credit,
-- so "Roadside Picnic" was saved with authors
--   {Аркадий Стругацкий, Борис Стругацкий, Arkady and Boris Strugatsky}.
-- New books get cleaned in the app (src/domain/authors.ts); this applies the same rules
-- to the books saved before, for an English-reading club:
--   * joint credits become people ("Arkady and Boris Strugatsky" -> "Arkady Strugatsky",
--     "Boris Strugatsky");
--   * Cyrillic names are romanized, and dropped when a Latin spelling already lists the
--     person;
--   * names in other scripts (Japanese, Chinese...) are dropped when a Latin name is listed;
--   * the same person is listed once.
-- The helpers are dropped at the end, so nothing is left behind.

create function app.clean_name_key(p_name text)
returns text
language sql
immutable
as $$
  select btrim(regexp_replace(
    lower(regexp_replace(normalize(p_name, nfkd), '[̀-ͯ]', '', 'g')),
    '[^A-Za-z0-9\u00c0-\uffff]+', ' ', 'g'
  ))
$$;

create function app.clean_has_latin(p_name text)
returns boolean
language sql
immutable
as $$ select p_name ~ '[A-Za-zÀ-ɏḀ-ỿ]' $$;

create function app.clean_has_cyrillic(p_name text)
returns boolean
language sql
immutable
as $$ select p_name ~ '[Ѐ-ԯ]' $$;

-- Same romanization as transliterate() in src/domain/authors.ts.
create function app.clean_romanize(p_name text)
returns text
language plpgsql
immutable
as $$
declare
  -- Lower and upper case spelled out: lower() ignores Cyrillic under the C locale.
  v_from text[] := array['а','б','в','г','д','е','ё','ж','з','и','й','к','л','м','н','о','п','р','с','т','у','ф','х','ц','ч','ш','щ','ъ','ы','ь','э','ю','я','є','і','ї','ґ','ў','А','Б','В','Г','Д','Е','Ё','Ж','З','И','Й','К','Л','М','Н','О','П','Р','С','Т','У','Ф','Х','Ц','Ч','Ш','Щ','Ъ','Ы','Ь','Э','Ю','Я','Є','І','Ї','Ґ','Ў'];
  v_to text[] := array['a','b','v','g','d','e','yo','zh','z','i','y','k','l','m','n','o','p','r','s','t','u','f','kh','ts','ch','sh','shch','','y','','e','yu','ya','ye','i','yi','g','u','A','B','V','G','D','E','Yo','Zh','Z','I','Y','K','L','M','N','O','P','R','S','T','U','F','Kh','Ts','Ch','Sh','Shch','','Y','','E','Yu','Ya','Ye','I','Yi','G','U'];
  v_out text := '';
  v_ch text;
  v_pos int;
  v_i int;
  v_name text;
begin
  -- "-ий" / "-ый" read as "-y" ("Аркадий" -> "Arkady").
  v_name := regexp_replace(p_name, '([иыИЫ])й(?=$|[^\u0400-\u052f])', 'y', 'g');
  v_name := regexp_replace(v_name, '([ИЫ])Й(?=$|[^\u0400-\u052f])', 'Y', 'g');
  for v_i in 1 .. char_length(v_name) loop
    v_ch := substr(v_name, v_i, 1);
    v_pos := array_position(v_from, v_ch);
    v_out := v_out || case when v_pos is null then v_ch else v_to[v_pos] end;
  end loop;
  return v_out;
end;
$$;

create function app.clean_edit_distance(a text, b text)
returns int
language plpgsql
immutable
as $$
declare
  v_prev int[];
  v_row int[];
  i int;
  j int;
begin
  v_prev := array(select generate_series(0, char_length(b)));
  for i in 1 .. char_length(a) loop
    v_row := array[i];
    for j in 1 .. char_length(b) loop
      v_row := v_row || least(
        v_prev[j + 1] + 1,
        v_row[j] + 1,
        v_prev[j] + case when substr(a, i, 1) = substr(b, j, 1) then 0 else 1 end
      );
    end loop;
    v_prev := v_row;
  end loop;
  return v_prev[char_length(b) + 1];
end;
$$;

-- Each word may be a couple of letters off ("Strugatskiy" / "Strugatsky").
create function app.clean_same_romanized(p_romanized text, p_latin text)
returns boolean
language plpgsql
immutable
as $$
declare
  a text[] := regexp_split_to_array(app.clean_name_key(p_romanized), ' ');
  b text[] := regexp_split_to_array(app.clean_name_key(p_latin), ' ');
  i int;
begin
  if a = '{""}' or cardinality(a) <> cardinality(b) then
    return false;
  end if;
  for i in 1 .. cardinality(a) loop
    if app.clean_edit_distance(a[i], b[i]) > greatest(1, least(char_length(a[i]), char_length(b[i])) / 4) then
      return false;
    end if;
  end loop;
  return true;
end;
$$;

-- "Arkady and Boris Strugatsky" -> {Arkady Strugatsky, Boris Strugatsky}.
create function app.clean_split_joint(p_name text)
returns text[]
language plpgsql
immutable
as $$
declare
  v_parts text[] := regexp_split_to_array(p_name, '\s+(and|&|и)\s+', 'i');
  v_second text[];
begin
  if cardinality(v_parts) <> 2 or btrim(v_parts[1]) = '' or btrim(v_parts[2]) = '' then
    return array[p_name];
  end if;
  v_second := regexp_split_to_array(btrim(v_parts[2]), '\s+');
  if btrim(v_parts[1]) !~ '\s' and cardinality(v_second) >= 2 and btrim(v_parts[1]) ~ '^[A-ZА-ЯЁ]' then
    return array[btrim(v_parts[1]) || ' ' || v_second[cardinality(v_second)], btrim(v_parts[2])];
  end if;
  return array[btrim(v_parts[1]), btrim(v_parts[2])];
end;
$$;

create function app.clean_authors_tmp(p_authors text[])
returns text[]
language plpgsql
immutable
as $$
declare
  v_people text[] := '{}';
  v_out text[] := '{}';
  v_name text;
  v_romanized text;
  v_latin_count int;
begin
  foreach v_name in array coalesce(p_authors, '{}') loop
    v_name := btrim(regexp_replace(v_name, '\s+', ' ', 'g'));
    if v_name <> '' then
      v_people := v_people || app.clean_split_joint(v_name);
    end if;
  end loop;

  -- Latin spellings first, in the order given.
  foreach v_name in array v_people loop
    if (app.clean_has_latin(v_name) or v_name !~ '[\u0370-\uffff]')
       and not exists (select 1 from unnest(v_out) o where app.clean_name_key(o) = app.clean_name_key(v_name)) then
      v_out := v_out || v_name;
    end if;
  end loop;
  v_latin_count := cardinality(v_out);

  -- Then anyone listed only in another script.
  foreach v_name in array v_people loop
    continue when app.clean_has_latin(v_name) or v_name !~ '[\u0370-\uffff]';
    if app.clean_has_cyrillic(v_name) then
      v_romanized := app.clean_romanize(v_name);
      if not exists (select 1 from unnest(v_out) o where app.clean_same_romanized(v_romanized, o))
         and not exists (select 1 from unnest(v_out) o where app.clean_name_key(o) = app.clean_name_key(v_romanized)) then
        v_out := v_out || v_romanized;
      end if;
    elsif v_latin_count = 0
      and not exists (select 1 from unnest(v_out) o where app.clean_name_key(o) = app.clean_name_key(v_name)) then
      v_out := v_out || v_name;
    end if;
  end loop;

  return v_out[1:10];
end;
$$;

update public.books b
set authors = c.cleaned
from (select id, app.clean_authors_tmp(authors) as cleaned from public.books) c
where c.id = b.id
  and c.cleaned is distinct from b.authors;

drop function app.clean_authors_tmp(text[]);
drop function app.clean_split_joint(text);
drop function app.clean_same_romanized(text, text);
drop function app.clean_edit_distance(text, text);
drop function app.clean_romanize(text);
drop function app.clean_has_cyrillic(text);
drop function app.clean_has_latin(text);
drop function app.clean_name_key(text);
