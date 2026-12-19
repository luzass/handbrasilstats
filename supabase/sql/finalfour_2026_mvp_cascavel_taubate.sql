-- Read-only. Match any stage, including third place. Run in Supabase SQL Editor.
-- Exploratory index, not an official MVP rating:
-- field player = goals - non-goal shots - pass/technical errors
-- goalkeeper = saves - goals conceded (only shots on target).
with games as (
  select m.*, c.name as competition_name
  from public.matches m
  join public.competitions c on c.id = m.competition_id
  join public.teams h on h.id = m.home_team_id
  join public.teams a on a.id = m.away_team_id
  where c.year = 2026 and c.name = 'FinalFour 2026 - Masculino'
    and ((h.name ilike '%cascavel%' and a.name ilike '%taubat%')
      or (a.name ilike '%cascavel%' and h.name ilike '%taubat%'))
), shots as (
  select s.* from public.shot_events s join games g on g.id = s.match_id
  where s.deleted_at is null
), events as (
  select e.* from public.match_events e join games g on g.id = e.match_id
  where to_jsonb(e)->>'deleted_at' is null
), player_keys as (
  select match_id, team_id, player_id from shots where player_id is not null
  union
  select match_id, team_id, player_id from events where player_id is not null
), shooting as (
  select match_id, team_id, player_id, count(*) as chutes,
    count(*) filter (where shot_result = 'goal') as gols,
    count(*) filter (where shot_result = 'saved') as defendidos,
    count(*) filter (where shot_result = 'out') as fora,
    count(*) filter (where shot_result = 'post') as trave,
    count(*) filter (where shot_result = 'blocked') as bloqueados,
    count(*) filter (where zone_id between 1 and 5) as chutes_6m,
    count(*) filter (where zone_id between 1 and 5 and shot_result = 'goal') as gols_6m,
    count(*) filter (where zone_id in (7,8,9)) as chutes_9m,
    count(*) filter (where zone_id in (7,8,9) and shot_result = 'goal') as gols_9m,
    count(*) filter (where zone_id = 11) as chutes_7m,
    count(*) filter (where zone_id = 11 and shot_result = 'goal') as gols_7m,
    count(*) filter (where shot_result = 'goal' and attack_context = 'contra_ataque') as gols_contra_ataque
  from shots group by match_id, team_id, player_id
), errors as (
  select match_id, team_id, player_id,
    count(*) filter (where event_type::text = 'pass_error') as erros_passe,
    count(*) filter (where event_type::text = 'technical_error') as erros_tecnicos,
    count(*) filter (where event_type::text = 'suspension_2min') as exclusoes_2min,
    count(*) filter (where event_type::text = 'yellow_card') as amarelos,
    count(*) filter (where event_type::text = 'red_card') as vermelhos
  from events group by match_id, team_id, player_id
), field_players as (
  select k.match_id, t.name as time, p.full_name as atleta,
    coalesce(s.chutes,0) as chutes, coalesce(s.gols,0) as gols,
    round(100.0 * s.gols / nullif(s.chutes,0), 1) as aproveitamento_pct,
    coalesce(s.defendidos,0) as defendidos, coalesce(s.fora,0) as fora,
    coalesce(s.trave,0) as trave, coalesce(s.bloqueados,0) as bloqueados,
    coalesce(s.chutes_6m,0) as chutes_6m, coalesce(s.gols_6m,0) as gols_6m,
    coalesce(s.chutes_9m,0) as chutes_9m, coalesce(s.gols_9m,0) as gols_9m,
    coalesce(s.chutes_7m,0) as chutes_7m, coalesce(s.gols_7m,0) as gols_7m,
    coalesce(s.gols_contra_ataque,0) as gols_contra_ataque,
    coalesce(e.erros_passe,0) as erros_passe, coalesce(e.erros_tecnicos,0) as erros_tecnicos,
    coalesce(e.exclusoes_2min,0) as exclusoes_2min,
    coalesce(e.amarelos,0) as amarelos, coalesce(e.vermelhos,0) as vermelhos,
    coalesce(s.gols,0) - (coalesce(s.chutes,0) - coalesce(s.gols,0))
      - coalesce(e.erros_passe,0) - coalesce(e.erros_tecnicos,0) as indice_exploratorio
  from player_keys k join public.players p on p.id = k.player_id
  join public.teams t on t.id = k.team_id
  left join shooting s using (match_id, team_id, player_id)
  left join errors e using (match_id, team_id, player_id)
  where not exists (
    select 1 from public.match_players mp where mp.match_id = k.match_id
      and mp.team_id = k.team_id and mp.player_id = k.player_id and mp.is_goalkeeper is true
  )
), keeper_counts as (
  select s.match_id, case when s.team_id = g.home_team_id then g.away_team_id else g.home_team_id end as team_id,
    s.goalkeeper_player_id as player_id,
    count(*) filter (where s.shot_result = 'saved') as defesas,
    count(*) filter (where s.shot_result = 'goal') as gols_sofridos,
    count(*) filter (where s.zone_id = 11 and s.shot_result = 'saved') as defesas_7m,
    count(*) filter (where s.zone_id = 11 and s.shot_result = 'goal') as gols_sofridos_7m
  from shots s join games g on g.id = s.match_id
  where s.goalkeeper_player_id is not null and s.shot_result in ('saved','goal')
  group by s.match_id, case when s.team_id = g.home_team_id then g.away_team_id else g.home_team_id end,
    s.goalkeeper_player_id
), goalkeepers as (
  select k.match_id, t.name as time, p.full_name as atleta, k.defesas, k.gols_sofridos,
    k.defesas + k.gols_sofridos as enfrentados_no_alvo,
    round(100.0 * k.defesas / nullif(k.defesas + k.gols_sofridos,0), 1) as defesa_pct,
    k.defesas_7m, k.gols_sofridos_7m,
    round(100.0 * k.defesas_7m / nullif(k.defesas_7m + k.gols_sofridos_7m,0), 1) as defesa_7m_pct,
    k.defesas - k.gols_sofridos as indice_exploratorio
  from keeper_counts k join public.players p on p.id = k.player_id
  join public.teams t on t.id = k.team_id
), teams as (
  select match_id, team_id, count(*) as chutes,
    count(*) filter (where shot_result = 'goal') as gols
  from shots group by match_id, team_id
)
select jsonb_pretty(coalesce(jsonb_agg(jsonb_build_object(
  'partida_id', g.id, 'fase', g.match_stage,
  'mandante', h.name, 'visitante', a.name,
  'placar', jsonb_build_array(g.score_home, g.score_away),
  'totais_por_time', coalesce((select jsonb_agg(jsonb_build_object('time', t.name,
    'chutes', coalesce(s.chutes,0), 'gols', coalesce(s.gols,0)) order by t.name)
    from public.teams t left join teams s on s.match_id = g.id and s.team_id = t.id
    where t.id in (g.home_team_id, g.away_team_id)), '[]'::jsonb),
  'ranking_jogadores', coalesce((select jsonb_agg(to_jsonb(f) - 'match_id'
    order by f.indice_exploratorio desc, f.gols desc, f.atleta)
    from field_players f where f.match_id = g.id), '[]'::jsonb),
  'ranking_goleiros', coalesce((select jsonb_agg(to_jsonb(k) - 'match_id'
    order by k.indice_exploratorio desc, k.defesas desc, k.atleta)
    from goalkeepers k where k.match_id = g.id), '[]'::jsonb)
) order by g.match_datetime), '[]'::jsonb)) as dados_mvp
from games g join public.teams h on h.id = g.home_team_id
join public.teams a on a.id = g.away_team_id;
