-- Cards with a look of their own (Connor, 2026-12-24): "maybe we add another option for styling
-- your cards independently of your theme color?" Part of your page's theme, beside the backdrop
-- and accent, so friends see it on your page. How strong a color a card can take with its text
-- still readable is worked out in the apps (src/domain/app-theme.ts and AppTheme.swift).
--   match: see-through, your backdrop shows (how cards have always looked)
--   plain: the app's own solid card
--   accent: your accent color
--   custom: card_color, "#rrggbb"

alter table public.profile_pages
  add column card_style text not null default 'match',
  add column card_color text,
  add constraint profile_pages_card_style check (card_style in ('match', 'plain', 'accent', 'custom')),
  add constraint profile_pages_card_color check (card_color is null or card_color ~ '^#[0-9a-f]{6}$'),
  add constraint profile_pages_custom_card check (card_style <> 'custom' or card_color is not null);

/**
 * Someone's page, as the viewer may see it.
 * Same as 20270305000100_private_books_streak_fixes.sql, plus the theme's cards.
 */
CREATE OR REPLACE FUNCTION public.profile_space(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_me uuid := auth.uid();
  v_page public.profile_pages;
  v_books boolean;
begin
  if v_me is null or p_user is null then
    return null;
  end if;
  if p_user <> v_me and app.is_blocked_pair(v_me, p_user) then
    return null;
  end if;
  if not exists (select 1 from public.profiles where id = p_user) then
    return null;
  end if;
  select * into v_page from public.profile_pages where user_id = p_user;
  v_books := app.can_see_reader(p_user);
  return jsonb_build_object(
    'status', case
      when v_page.status_text is not null and (v_page.status_pinned or v_page.status_set_at > now() - interval '7 days')
        then jsonb_build_object('text', v_page.status_text, 'set_at', v_page.status_set_at, 'pinned', v_page.status_pinned)
    end,
    'theme', jsonb_build_object(
      'backdrop', coalesce(v_page.backdrop, 'glow'),
      'accent', coalesce(v_page.accent, 'cream'),
      'font', coalesce(v_page.heading_font, 'serif'),
      'accent_color', v_page.accent_color,
      'backdrop_color', v_page.backdrop_color,
      'card_style', coalesce(v_page.card_style, 'match'),
      'card_color', v_page.card_color
    ),
    'shows_books', v_books,
    'top_books', case when v_books then coalesce((
      select jsonb_agg(app.profile_book_json(p_user, t.book_id) order by t.position)
      from public.top_books t where t.user_id = p_user
        and (p_user = v_me or not app.keeps_private(p_user, t.book_id))
    ), '[]'::jsonb) else '[]'::jsonb end,
    'theme_book', case when v_books and v_page.theme_book_id is not null
        and (p_user = v_me or not app.keeps_private(p_user, v_page.theme_book_id))
      then app.profile_book_json(p_user, v_page.theme_book_id) || jsonb_build_object('note', v_page.theme_note)
    end,
    'panels', jsonb_build_object(
      'order', to_jsonb(coalesce(v_page.panel_order, '{}')),
      'hidden', to_jsonb(coalesce(v_page.panels_hidden, '{}'))
    ),
    'favorites', jsonb_build_object(
      'authors', to_jsonb(coalesce(v_page.favorite_authors, '{}')),
      'series', to_jsonb(coalesce(v_page.favorite_series, '{}'))
    ),
    'prompts', coalesce(v_page.prompts, '[]'::jsonb),
    -- The review they chose, while it still has words.
    'featured_review', case when v_books and v_page.featured_review_id is not null then (
      select app.profile_book_json(p_user, ub.book_id) || jsonb_build_object(
        'rating', ub.rating,
        'review', ub.review,
        'has_spoilers', ub.review_has_spoilers,
        'reviewed_at', ub.reviewed_at
      )
      from public.user_books ub
      where ub.id = v_page.featured_review_id and ub.user_id = p_user and ub.review is not null
        and (p_user = v_me or not ub.private)
    ) end,
    -- The shelf they chose: its name, how many books, and the first twelve in their order.
    'featured_shelf', case when v_books and v_page.featured_collection_id is not null then (
      select jsonb_build_object(
        'id', c.id,
        'name', c.name,
        'description', c.description,
        'count', (
          select count(*) from public.collection_books cb
          join public.user_books ub on ub.id = cb.user_book_id
          where cb.collection_id = c.id and (p_user = v_me or not ub.private)
        ),
        'books', coalesce((
          select jsonb_agg(app.profile_book_json(p_user, first.book_id) order by first.position, first.added_at desc)
          from (
            select ub.book_id, cb.position, cb.added_at
            from public.collection_books cb
            join public.user_books ub on ub.id = cb.user_book_id
            where cb.collection_id = c.id and (p_user = v_me or not ub.private)
            order by cb.position, cb.added_at desc
            limit 12
          ) first
        ), '[]'::jsonb)
      )
      from public.collections c
      where c.id = v_page.featured_collection_id and c.user_id = p_user
    ) end
  );
end;
$function$;

revoke execute on function public.profile_space(uuid) from public, anon;
grant execute on function public.profile_space(uuid) to authenticated;
