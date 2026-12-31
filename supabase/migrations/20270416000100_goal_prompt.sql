-- Home's "Set your 2027 reading goal" card (web + iPhone), in December and January for
-- readers with no goal for the new year. The year it was closed for, so closing it puts it away
-- on every device and the next new year can ask again. Setting a goal needs no mark: the goal
-- itself keeps the card away. Private like the rest of signup_answers.
alter table public.signup_answers
  add column goal_prompt_closed_for smallint
    constraint signup_answers_goal_prompt_year check (goal_prompt_closed_for between 2000 and 2100);
