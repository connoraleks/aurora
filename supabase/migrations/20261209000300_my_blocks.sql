-- The people you've blocked, so you can unblock them.
--
-- profiles RLS hides both sides of a block from each other, which also hides the
-- blocked person's name from the blocker's own block list. This returns just enough
-- to recognise them, and only for blocks the caller made.

create function public.my_blocks()
returns table (id uuid, username text, display_name text, avatar_url text, blocked_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.username, p.display_name, p.avatar_url, b.created_at
  from public.blocks b
  join public.profiles p on p.id = b.blocked_id
  where b.blocker_id = auth.uid()
  order by b.created_at desc;
$$;

revoke execute on function public.my_blocks() from public, anon;
grant execute on function public.my_blocks() to authenticated;
