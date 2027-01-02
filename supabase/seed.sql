-- Run on a database made on a computer (`supabase start`, `supabase db reset`), after every
-- migration; never on the live one. The migrations give the background jobs the live site's
-- address, and a copy that keeps them calls bookworms.live for every notification and job of its
-- own: the click-through tests of the website and the Android app did, thousands of times a day.
-- Without an address a job does nothing (app.call_site_job).
-- Only where nobody has an account yet, so it changes nothing if it ever meets a database in use.
delete from app.config
where value like 'https://bookworms.live/%'
  and not exists (select 1 from auth.users);
