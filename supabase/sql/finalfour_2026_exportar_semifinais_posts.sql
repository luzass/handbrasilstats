-- Read-only: returns one JSON document for social posts, one entry per semifinal.
with games as (
  select m.*, c.name as competition_name
  from public.matches m
  join public.competitions c on c.id = m.competition_id
  where c.year = 2026
    and c.name in ('FinalFour 2026 - Feminino', 'FinalFour 2026 - Masculino')
    and m.match_stage = 'semifinal'
), shots as (
  select s.* from public.shot_events s
  join games g on g.id = s.match_id
  where s.deleted_at is null
), events as (
  select e.* from public.match_events e
  join games g on g.id = e.match_id
  where to_jsonb(e)->>'deleted_at' is null
), team_shots as (
  select match_id, team_id, null::uuid as player_id, zone_id, shot_result, attack_context,
    true as is_team from shots
  union all
  select match_id, team_id, player_id, zone_id, shot_result, attack_context, false
  from shots where player_id is not null
), shooting as (
  select match_id, team_id, player_id, is_team,
    count(*) as arremessos,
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
  from team_shots group by match_id, team_id, player_id, is_team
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
  group by s.match_id, case when s.team_id = g.home_team_id then g.away_team_id else g.home_team_id end,
    s.goalkeeper_player_id
), zones as (
  select match_id, team_id, player_id, zone_id, goal_zone_id,
    count(*) as chutes, count(*) filter (where shot_result = 'goal') as gols
  from shots group by match_id, team_id, player_id, zone_id, goal_zone_id
), team_data as (
  select g.id as match_id, t.id as team_id, t.name,
    jsonb_build_object(
      'time', t.name,
      'geral', coalesce(to_jsonb(s) - 'match_id' - 'team_id' - 'player_id' - 'is_team', '{}'::jsonb)
        || jsonb_build_object(
          'aproveitamento_pct', round(100.0 * s.gols / nullif(s.arremessos,0), 1),
          'aprov_6m_pct', round(100.0 * s.gols_6m / nullif(s.chutes_6m,0), 1),
          'aprov_9m_pct', round(100.0 * s.gols_9m / nullif(s.chutes_9m,0), 1),
          'aprov_7m_pct', round(100.0 * s.gols_7m / nullif(s.chutes_7m,0), 1)),
      'eventos', coalesce(to_jsonb(d) - 'match_id' - 'team_id' - 'player_id' - 'team_total', '{}'::jsonb),
      'zonas_time', coalesce((
        select jsonb_agg(to_jsonb(z) - 'match_id' - 'team_id' - 'player_id' order by z.zone_id, z.goal_zone_id)
        from zones z where z.match_id = g.id and z.team_id = t.id
      ), '[]'::jsonb),
      'jogadores', coalesce((
        select jsonb_agg(jsonb_build_object(
          'nome', p.full_name,
          'arremessos', (to_jsonb(a) - 'match_id' - 'team_id' - 'player_id' - 'is_team')
            || jsonb_build_object(
              'aproveitamento_pct', round(100.0 * a.gols / nullif(a.arremessos,0), 1),
              'aprov_6m_pct', round(100.0 * a.gols_6m / nullif(a.chutes_6m,0), 1),
              'aprov_9m_pct', round(100.0 * a.gols_9m / nullif(a.chutes_9m,0), 1),
              'aprov_7m_pct', round(100.0 * a.gols_7m / nullif(a.chutes_7m,0), 1)),
          'eventos', coalesce(to_jsonb(e) - 'match_id' - 'team_id' - 'player_id' - 'team_total', '{}'::jsonb),
          'zonas', coalesce((select jsonb_agg(to_jsonb(z) - 'match_id' - 'team_id' - 'player_id' order by z.zone_id, z.goal_zone_id)
            from zones z where z.match_id = g.id and z.team_id = t.id and z.player_id = p.id), '[]'::jsonb)
        ) order by p.full_name)
        from public.players p
        left join shooting a on a.match_id = g.id and a.team_id = t.id and a.player_id = p.id and not a.is_team
        left join discipline e on e.match_id = g.id and e.team_id = t.id and e.player_id = p.id and e.team_total = 0
        where a.player_id is not null or e.player_id is not null
      ), '[]'::jsonb),
      'goleiros', coalesce((
        select jsonb_agg(jsonb_build_object(
          'nome', p.full_name,
          'geral', to_jsonb(k) - 'match_id' - 'team_id' - 'player_id',
          'defesa_pct', round(100.0 * k.defesas / nullif(k.enfrentados_no_alvo,0), 1),
          'defesa_7m_pct', round(100.0 * k.defesas_7m / nullif(k.enfrentados_7m,0), 1),
          'zonas', coalesce((
            select jsonb_agg(x.data order by x.zone_id, x.goal_zone_id)
            from (
              select s.zone_id, s.goal_zone_id, jsonb_build_object(
                'zona_origem', s.zone_id, 'zona_gol', s.goal_zone_id,
                'defesas', count(*) filter (where s.shot_result = 'saved'),
                'gols_sofridos', count(*) filter (where s.shot_result = 'goal'),
                'enfrentados_no_alvo', count(*) filter (where s.shot_result in ('goal','saved'))
              ) as data
              from shots s where s.match_id = g.id and s.goalkeeper_player_id = k.player_id
                and s.team_id <> t.id
              group by s.zone_id, s.goal_zone_id
            ) x
          ), '[]'::jsonb)
        ) order by p.full_name)
        from keepers k join public.players p on p.id = k.player_id
        where k.match_id = g.id and k.team_id = t.id
      ), '[]'::jsonb)
    ) as data
  from games g join public.teams t on t.id in (g.home_team_id, g.away_team_id)
  left join shooting s on s.match_id = g.id and s.team_id = t.id and s.is_team
  left join discipline d on d.match_id = g.id and d.team_id = t.id and d.team_total = 1
)
select jsonb_pretty(coalesce(jsonb_agg(jsonb_build_object(
  'campeonato', g.competition_name, 'partida_id', g.id,
  'mandante', h.name, 'visitante', a.name,
  'placar', jsonb_build_array(g.score_home, g.score_away),
  'times', (select jsonb_agg(td.data order by td.team_id) from team_data td where td.match_id = g.id)
) order by g.competition_name, g.match_datetime), '[]'::jsonb)) as dados_posts
from games g join public.teams h on h.id = g.home_team_id
join public.teams a on a.id = g.away_team_id;
