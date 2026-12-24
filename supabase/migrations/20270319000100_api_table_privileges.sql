-- The two roles the API signs requests as (anon, authenticated) held TRUNCATE, REFERENCES and
-- TRIGGER on most tables (and MAINTAIN on Postgres 17). Nothing asked for them: Supabase's
-- default privileges hand them to every table the migrations create. Row-level security does
-- not cover TRUNCATE, so the only thing between a signed-in reader and an empty table was
-- that the API has no way to send one. Take them away, here and for tables made later.
-- What each table needs (select, insert, update, delete) stays as its own migration granted it.

revoke truncate, references, trigger on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, references, trigger on tables from anon, authenticated;

-- MAINTAIN (vacuum, reindex, lock table) exists from Postgres 17, which the live project runs.
do $$
begin
  if current_setting('server_version_num')::int >= 170000 then
    execute 'revoke maintain on all tables in schema public from anon, authenticated';
    execute 'alter default privileges in schema public revoke maintain on tables from anon, authenticated';
  end if;
end
$$;
