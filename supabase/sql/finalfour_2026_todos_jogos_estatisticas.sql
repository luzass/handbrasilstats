-- Read-only export. One row per match; includes both categories and all stages.
with games as (
  select m.*, c.name as competition_name
  from public.matches m join public.competitions c on c.id = m.competition_id
  where c.year = 2026
    and c.name in ('FinalFour 2026 - Feminino', 'FinalFour 2026 - Masculino')
), shots as (
  select s.* from public.shot_events s join games g on g.id = s.match_id
  where s.deleted_at is null
), events as (
  select e.* from public.match_events e join games g on g.id = e.match_id
  where to_jsonb(e)->>'deleted_at' is null
), shooting as (
  select match_id, team_id, player_id, grouping(player_id) as team_total,
    count(*) as chutes, count(*) filter (where shot_result = 'goal') as gols,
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
  from shots group by grouping sets ((match_id, team_id), (match_id, team_id, player_id))
), discipline as (
  select match_id, team_id, player_id, grouping(player_id) as team_total,
    count(*) filter (where event_type::text = 'pass_error') as erros_passe,
    count(*) filter (where event_type::text = 'technical_error') as erros_tecnicos,
    count(*) filter (where event_type::text = 'suspension_2min') as exclusoes_2min,
    count(*) filter (where event_type::text = 'yellow_card') as amarelos,
    count(*) filter (where event_type::text = 'red_card') as vermelhos,
    count(*) filter (where event_type::text = 'blue_card') as azuis
  from events group by grouping sets ((match_id, team_id), (match_id, team_id, player_id))
), keepers as (
  select s.match_id,
    case when s.team_id = g.home_team_id then g.away_team_id else g.home_team_id end as team_id,
    s.goalkeeper_player_id as player_id,
    count(*) filter (where s.shot_result in ('goal','saved')) as enfrentados_no_alvo,
    count(*) filter (where s.shot_result = 'saved') as defesas,
    count(*) filter (where s.shot_result = 'goal') as gols_sofridos,
    count(*) filter (where s.zone_id = 11 and s.shot_result in ('goal','saved')) as enfrentados_7m,
    count(*) filter (where s.zone_id = 11 and s.shot_result = 'saved') as defesas_7m
  from shots s join games g on g.id = s.match_id
  where s.goalkeeper_player_id is not null
    and s.team_id in (g.home_team_id, g.away_team_id)
  group by s.match_id, case when s.team_id = g.home_team_id then g.away_team_id else g.home_team_id end,
    s.goalkeeper_player_id
), zones as (
  select match_id, team_id, player_id, zone_id, goal_zone_id, count(*) as chutes,
    count(*) filter (where shot_result = 'goal') as gols,
    count(*) filter (where shot_result = 'saved') as defesas,
    count(*) filter (where shot_result = 'out') as fora,
    count(*) filter (where shot_result = 'post') as trave,
    count(*) filter (where shot_result = 'blocked') as bloqueados
  from shots group by match_id, team_id, player_id, zone_id, goal_zone_id
), athlete_ids as (
  select match_id, team_id, player_id from shooting where team_total = 0 and player_id is not null
  union
  select match_id, team_id, player_id from discipline where team_total = 0 and player_id is not null
  union
  select mp.match_id, mp.team_id, mp.player_id from public.match_players mp
  join games g on g.id = mp.match_id where mp.is_active_in_match is true
), team_data as (
  select g.id as match_id, t.id as team_id, jsonb_build_object(
    'time', t.name,
    'geral', coalesce(to_jsonb(s) - 'match_id' - 'team_id' - 'player_id' - 'team_total', '{}'::jsonb)
      || jsonb_build_object('aproveitamento_pct', round(100.0*s.gols/nullif(s.chutes,0),1),
        'aprov_6m_pct', round(100.0*s.gols_6m/nullif(s.chutes_6m,0),1),
        'aprov_9m_pct', round(100.0*s.gols_9m/nullif(s.chutes_9m,0),1),
        'aprov_7m_pct', round(100.0*s.gols_7m/nullif(s.chutes_7m,0),1)),
    'eventos', coalesce(to_jsonb(d) - 'match_id' - 'team_id' - 'player_id' - 'team_total', '{}'::jsonb),
    'zonas_time', coalesce((select jsonb_agg(to_jsonb(z) - 'match_id' - 'team_id' - 'player_id'
      order by z.zone_id, z.goal_zone_id) from zones z where z.match_id = g.id and z.team_id = t.id), '[]'::jsonb),
    'jogadores', coalesce((
      select jsonb_agg(jsonb_build_object('nome', p.full_name,
        'camisa', mp.shirt_number,
        'arremessos', coalesce(to_jsonb(a) - 'match_id' - 'team_id' - 'player_id' - 'team_total', '{}'::jsonb)
          || jsonb_build_object('aproveitamento_pct', round(100.0*a.gols/nullif(a.chutes,0),1),
            'aprov_6m_pct', round(100.0*a.gols_6m/nullif(a.chutes_6m,0),1),
            'aprov_9m_pct', round(100.0*a.gols_9m/nullif(a.chutes_9m,0),1),
            'aprov_7m_pct', round(100.0*a.gols_7m/nullif(a.chutes_7m,0),1)),
        'eventos', coalesce(to_jsonb(e) - 'match_id' - 'team_id' - 'player_id' - 'team_total', '{}'::jsonb),
        'zonas', coalesce((select jsonb_agg(to_jsonb(z) - 'match_id' - 'team_id' - 'player_id'
          order by z.zone_id, z.goal_zone_id) from zones z
          where z.match_id = g.id and z.team_id = t.id and z.player_id = p.id), '[]'::jsonb)
      ) order by p.full_name)
      from athlete_ids k join public.players p on p.id = k.player_id
      left join shooting a on a.match_id = k.match_id and a.team_id = k.team_id and a.player_id = k.player_id and a.team_total = 0
      left join discipline e on e.match_id = k.match_id and e.team_id = k.team_id and e.player_id = k.player_id and e.team_total = 0
      left join lateral (select x.shirt_number from public.match_players x
        where x.match_id = k.match_id and x.team_id = k.team_id and x.player_id = k.player_id limit 1) mp on true
      where k.match_id = g.id and k.team_id = t.id and not exists (
        select 1 from public.match_players x where x.match_id = k.match_id and x.team_id = k.team_id
          and x.player_id = k.player_id and x.is_goalkeeper is true
      )
    ), '[]'::jsonb),
    'goleiros', coalesce((
      select jsonb_agg(jsonb_build_object('nome', p.full_name,
        'geral', to_jsonb(k) - 'match_id' - 'team_id' - 'player_id',
        'defesa_pct', round(100.0*k.defesas/nullif(k.enfrentados_no_alvo,0),1),
        'defesa_7m_pct', round(100.0*k.defesas_7m/nullif(k.enfrentados_7m,0),1)
      ) order by p.full_name)
      from keepers k join public.players p on p.id = k.player_id
      where k.match_id = g.id and k.team_id = t.id
    ), '[]'::jsonb),
    'placar_confere_com_lances', coalesce(s.gols,0) =
      case when t.id = g.home_team_id then g.score_home else g.score_away end
  ) as data
  from games g join public.teams t on t.id in (g.home_team_id, g.away_team_id)
  left join shooting s on s.match_id = g.id and s.team_id = t.id and s.team_total = 1
  left join discipline d on d.match_id = g.id and d.team_id = t.id and d.team_total = 1
)
select g.competition_name as campeonato, g.id as partida_id, g.match_stage as fase,
  g.status, g.scout_status, h.name as mandante, a.name as visitante,
  g.score_home as gols_mandante, g.score_away as gols_visitante,
  jsonb_pretty((select jsonb_agg(td.data order by td.team_id) from team_data td where td.match_id = g.id)) as dados_times
from games g join public.teams h on h.id = g.home_team_id
join public.teams a on a.id = g.away_team_id
order by g.competition_name, g.match_datetime, g.id;
