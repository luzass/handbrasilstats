-- Read-only audit. Run in the Supabase SQL Editor (not the public app).
-- 1. Inspect how the statistics views aggregate their sources.
select schemaname, viewname, definition
from pg_views
where schemaname = 'public'
  and viewname in ('v_team_player_stats_total', 'v_team_competition_stats',
                   'v_match_player_stats', 'v_match_goalkeeper_stats', 'v_match_live_stats')
order by viewname;

-- 2. Repeated sequence numbers within a match are candidates, not proof of duplicates.
select match_id, sequence_order, count(*) as rows,
       array_agg(id order by id) as event_ids
from public.shot_events
group by match_id, sequence_order
having count(*) > 1
order by rows desc, match_id, sequence_order;

-- 3. Identical sporting fields across different IDs: inspect before correcting.
-- Legitimate repeated shots can share these fields; do not delete automatically.
select match_id, team_id, player_id, goalkeeper_player_id, period, minute, second,
       zone_id, goal_zone_id, shot_result, shot_type, count(*) as rows,
       array_agg(id order by sequence_order, id) as event_ids
from public.shot_events
group by match_id, team_id, player_id, goalkeeper_player_id, period, minute, second,
         zone_id, goal_zone_id, shot_result, shot_type
having count(*) > 1
order by rows desc, match_id;

-- 4. Compare the team player view with raw events, across all teams.
-- Differences can also reflect filters or competition scope in the view.
with raw as (
  select team_id, player_id, count(*) as shots,
         count(*) filter (where shot_result = 'goal') as goals
  from public.shot_events
  group by team_id, player_id
), totals as (
  select team_id, player_id, sum(shots) as shots, sum(goals) as goals,
         count(*) as view_rows
  from public.v_team_player_stats_total
  group by team_id, player_id
)
select coalesce(t.team_id, r.team_id) as team_id,
       coalesce(t.player_id, r.player_id) as player_id,
       t.view_rows, t.shots as view_shots, r.shots as raw_shots,
       t.goals as view_goals, r.goals as raw_goals
from totals t full join raw r using (team_id, player_id)
where coalesce(t.shots, 0) <> coalesce(r.shots, 0)
   or coalesce(t.goals, 0) <> coalesce(r.goals, 0)
order by team_id, player_id;

-- 5. Match-level totals versus the sum of player events (including unassigned shots).
select match_id, team_id, count(*) as shots,
       count(*) filter (where shot_result = 'goal') as goals,
       count(*) filter (where player_id is null) as unassigned
from public.shot_events
group by match_id, team_id
order by match_id, team_id;
