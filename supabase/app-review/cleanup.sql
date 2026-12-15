-- Removes exactly what seed.sql added: Review Buddy and everything of theirs, the App Review
-- Book Club, and the demo account's sample books, logs, shelf and quotes. Anything the demo
-- account added by itself stays, and so do the shared catalog rows in public.books. Run by
-- hand in the Supabase SQL editor; safe to run when nothing is there.

begin;

do $cleanup$
declare
  c_reviewer_hash constant text := 'c9c504e5b8c088b3c2c58c07c945ae05b63178672636faa27ba2fcb9c5d0ef29';
  c_marker        constant text := 'app-review-sample';
  c_buddy         constant uuid := '7ed36320-d979-4b33-8055-653b526477ea';
  c_club          constant uuid := '8e6cc6fe-3917-4f19-9153-ad4ae5c4dd42';
  c_shelf         constant uuid := '711d100c-0dfb-43e6-b0ae-bbc8094bb09a';
  v_me uuid;
begin
  select u.id into v_me
  from auth.users u
  where encode(sha256(convert_to(lower(trim(u.email::text)), 'UTF8')), 'hex') = c_reviewer_hash;

  -- The club takes its books, comments, meeting, poll and notifications with it.
  delete from public.clubs where id = c_club;

  -- Review Buddy's cheers, friendship, shelf and quotes go with the account.
  delete from public.notifications where actor_id = c_buddy;
  delete from auth.users where id = c_buddy;

  if v_me is not null then
    delete from public.quotes
    where user_id = v_me and id in (
      '0233843c-f5bd-4749-a626-781200c22543', '2a682605-c8b4-4d19-b668-a244bf3572e3',
      '662ac7cf-6681-432f-b87e-034495f7077d', 'b4023c36-a027-433d-ad01-ab152b94a625'
    );
    delete from public.collections where user_id = v_me and id = c_shelf;
    delete from public.user_books where user_id = v_me and external_id = c_marker;
  end if;
end
$cleanup$;

commit;
