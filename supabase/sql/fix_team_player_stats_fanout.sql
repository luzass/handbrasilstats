-- Fix multiplication of shots by disciplinary events in the team player view.
-- Run in Supabase SQL Editor. This changes the view, not the underlying events.
begin;

create or replace view public.v_team_player_stats_total as
with shot_totals as (
  select se.team_id, se.player_id,
    count(*) as shots,
    count(*) filter (where se.shot_result = 'goal') as goals,
    count(*) filter (where se.zone_id = any(array[7,8,9])) as shots_9m,
    count(*) filter (where se.shot_result = 'goal' and se.zone_id = any(array[7,8,9])) as goals_9m,
    count(*) filter (where se.zone_id = 11) as shots_7m,
    count(*) filter (where se.shot_result = 'goal' and se.zone_id = 11) as goals_7m,
    count(*) filter (where se.shot_result = 'goal' and se.attack_context = 'contra_ataque') as counter_attack_goals,
    count(*) filter (where se.shot_result = 'out') as shots_out,
    count(*) filter (where se.shot_result = 'blocked') as shots_blocked
  from public.shot_events se
  where se.deleted_at is null
  group by se.team_id, se.player_id
), discipline as (
  select me.team_id, me.player_id,
    count(*) filter (where me.event_type = 'suspension_2min') as suspensions_2min,
    count(*) filter (where me.event_type = 'yellow_card') as yellow_cards,
    count(*) filter (where me.event_type = 'red_card') as red_cards,
    count(*) filter (where me.event_type = 'blue_card') as blue_cards
  from public.match_events me
  group by me.team_id, me.player_id
)
select s.team_id, t.name as team_name, s.player_id, p.full_name as player_name,
  p.primary_position, s.shots, s.goals,
  public.safe_percentage(s.goals::numeric, s.shots::numeric) as shot_percentage,
  s.shots_9m, s.goals_9m,
  public.safe_percentage(s.goals_9m::numeric, s.shots_9m::numeric) as shot_percentage_9m,
  s.shots_7m, s.goals_7m,
  public.safe_percentage(s.goals_7m::numeric, s.shots_7m::numeric) as shot_percentage_7m,
  s.counter_attack_goals, s.shots_out, s.shots_blocked,
  coalesce(d.suspensions_2min, 0) as suspensions_2min,
  coalesce(d.yellow_cards, 0) as yellow_cards,
  coalesce(d.red_cards, 0) as red_cards,
  coalesce(d.blue_cards, 0) as blue_cards
from shot_totals s
join public.players p on p.id = s.player_id
join public.teams t on t.id = s.team_id
left join discipline d on d.player_id = s.player_id and d.team_id = s.team_id;

notify pgrst, 'reload schema';
commit;

-- Verify the reported athlete after applying.
select player_name, shots, goals, shot_percentage
from public.v_team_player_stats_total
where player_id = 'e6fccddc-b80d-4cb4-8da9-f1c9f0a313d5';
