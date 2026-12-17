import 'package:supabase_flutter/supabase_flutter.dart';

class WaTeamReportRepository {
  final SupabaseClient _supabase = Supabase.instance.client;

  Future<List<Map<String, dynamic>>> getCompetitions() async {
    final response = await _supabase
        .from('competitions')
        .select('id, name, gender, year');

    final competitions =
        (response as List)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .where((item) {
              final name = (item['name'] as String? ?? '').toLowerCase();
              final compactName = name.replaceAll(RegExp('[^a-z0-9]'), '');
              return compactName.contains('wa') || name.contains('interatl') ||
                  compactName.contains('finalfour');
            })
            .toList()
          ..sort((a, b) {
            final genderCompare = _gender(a).compareTo(_gender(b));
            if (genderCompare != 0) return genderCompare;
            return ((b['year'] as num?)?.toInt() ?? 0).compareTo(
              (a['year'] as num?)?.toInt() ?? 0,
            );
          });

    return competitions;
  }

  Future<Map<String, dynamic>> getCompetitionReport({
    required Map<String, dynamic> competition,
    String? matchId,
  }) async {
    final competitionId = competition['id'] as String;
    final matchResponse = await _supabase
        .from('matches')
        .select('''
          id,
          home_team_id,
          away_team_id,
          score_home,
          score_away,
          status,
          match_stage,
          match_datetime,
          home_team:teams!matches_home_team_id_fkey(id, name, short_name, shield_url),
          away_team:teams!matches_away_team_id_fkey(id, name, short_name, shield_url)
        ''')
        .eq('competition_id', competitionId)
        .order('match_datetime');

    final matches = (matchResponse as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .where((item) => matchId == null || item['id'] == matchId)
        .toList();
    final teams = <String, Map<String, dynamic>>{};

    for (final match in matches) {
      for (final side in ['home_team', 'away_team']) {
        final rawTeam = match[side];
        if (rawTeam is Map) {
          final team = Map<String, dynamic>.from(rawTeam);
          final id = team['id'] as String?;
          if (id != null) teams[id] = team;
        }
      }
    }

    if (matches.isEmpty) {
      return {
        'competition': competition,
        'teams': <String, Map<String, dynamic>>{},
        'matches': matches,
        'team_stats': <String, Map<String, dynamic>>{},
        'players': <String, Map<String, dynamic>>{},
        'goalkeepers': <String, Map<String, dynamic>>{},
        'shots': <String, List<Map<String, dynamic>>>{},
      };
    }

    final matchIds = matches.map((match) => match['id'] as String).toList();
    final responses = await Future.wait([
      _supabase
          .from('v_match_live_stats')
          .select()
          .inFilter('match_id', matchIds),
      _supabase
          .from('v_match_player_stats')
          .select()
          .inFilter('match_id', matchIds),
      _supabase
          .from('v_match_goalkeeper_stats')
          .select()
          .inFilter('match_id', matchIds),
      _supabase
          .from('shot_events')
          .select(
            'match_id, team_id, player_id, goalkeeper_player_id, zone_id, goal_zone_id, shot_type, shot_result, possession_retained, attack_context',
          )
          .inFilter('match_id', matchIds),
      _supabase
          .from('match_events')
          .select('match_id, team_id, player_id, event_type')
          .inFilter('match_id', matchIds),
    ]);

    final teamStats = <String, Map<String, dynamic>>{};
    for (final raw in responses[0] as List) {
      final row = Map<String, dynamic>.from(raw as Map);
      final teamId = row['team_id'] as String?;
      if (teamId != null) _addStats(teamStats, teamId, row);
    }

    final players = <String, Map<String, dynamic>>{};
    for (final raw in responses[1] as List) {
      final row = Map<String, dynamic>.from(raw as Map);
      final playerId = row['player_id'] as String?;
      final teamId = row['team_id'] as String?;
      if (playerId == null || teamId == null) continue;
      final key = '$teamId::$playerId';
      _addStats(players, key, row, nameKey: 'player_name');
    }

    final goalkeepers = <String, Map<String, dynamic>>{};
    for (final raw in responses[2] as List) {
      final row = Map<String, dynamic>.from(raw as Map);
      final playerId = row['player_id'] as String?;
      final teamId = row['team_id'] as String?;
      if (playerId == null || teamId == null) continue;
      final key = '$teamId::$playerId';
      _addStats(goalkeepers, key, row, nameKey: 'goalkeeper_name');
    }

    // A goalkeeper can also appear in the general player view.
    final playerIds = {
      for (final player in players.values) player['player_id'] as String,
    };
    if (playerIds.isNotEmpty) {
      final profiles = await _supabase.from('players')
          .select('id, full_name, primary_position').inFilter('id', playerIds.toList());
      for (final profile in profiles) {
        final position = (profile['primary_position'] as String? ?? '').toLowerCase();
        if (!position.contains('goleir')) continue;
        final id = profile['id'];
        final keys = players.keys.where((key) => players[key]!['player_id'] == id).toList();
        for (final key in keys) {
          final player = players.remove(key)!;
          goalkeepers.putIfAbsent(key, () => {
            'player_id': id,
            'team_id': player['team_id'],
            'goalkeeper_name': profile['full_name'],
          });
        }
      }
    }
    for (final key in goalkeepers.keys) {
      players.remove(key);
    }

    final shots = <String, List<Map<String, dynamic>>>{};
    for (final raw in responses[3] as List) {
      final row = Map<String, dynamic>.from(raw as Map);
      final teamId = row['team_id'] as String?;
      if (teamId != null) shots.putIfAbsent(teamId, () => []).add(row);
    }

    final opponents = <String, String>{};
    for (final match in matches) {
      final home = match['home_team_id'] as String?;
      final away = match['away_team_id'] as String?;
      if (home != null && away != null) {
        opponents['${match['id']}::$home'] = away;
        opponents['${match['id']}::$away'] = home;
      }
    }
    final facedByKeeper = <String, List<Map<String, dynamic>>>{};
    for (final teamShots in shots.values) {
      for (final shot in teamShots) {
        final keeper = shot['goalkeeper_player_id'] as String?;
        final team = opponents['${shot['match_id']}::${shot['team_id']}'];
        if (keeper == null || team == null) continue;
        final key = '$team::$keeper';
        goalkeepers.putIfAbsent(key, () => {'player_id': keeper, 'team_id': team});
        facedByKeeper.putIfAbsent(key, () => []).add(shot);
      }
    }
    for (final entry in goalkeepers.entries) {
      final faced = facedByKeeper[entry.key] ?? [];
      final stats = entry.value;
      for (final group in ['', '_7m', '_9m', '_6m', '_wing', '_counter_attack']) {
        final subset = faced.where((s) {
          final zone = s['zone_id'];
          return switch (group) {
            '_7m' => zone == 11,
            '_9m' => const {7, 8, 9}.contains(zone),
            '_6m' => const {2, 3, 4}.contains(zone),
            '_wing' => const {1, 5}.contains(zone),
            '_counter_attack' => s['attack_context'] == 'contra_ataque',
            _ => true,
          };
        });
        final saves = subset.where((s) => s['shot_result'] == 'saved').length;
        final goals = subset.where((s) => s['shot_result'] == 'goal').length;
        stats['saves$group'] = saves;
        stats['shots_faced$group'] = saves + goals;
        stats['goals_conceded$group'] = goals;
        stats['save_percentage$group'] = saves + goals == 0 ? 0 : saves * 100 / (saves + goals);
      }
    }
    final keeperIds = goalkeepers.values.where((g) => g['goalkeeper_name'] == null)
        .map((g) => g['player_id'] as String).toSet().toList();
    if (keeperIds.isNotEmpty) {
      final names = await _supabase.from('players').select('id, full_name').inFilter('id', keeperIds);
      final byId = {for (final row in names) row['id']: row['full_name']};
      for (final keeper in goalkeepers.values) {
        keeper['goalkeeper_name'] ??= byId[keeper['player_id']];
      }
    }

    final events = (responses[4] as List)
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .toList();
    // Count events directly so team-only errors are included exactly once.
    for (final stats in [...teamStats.values, ...players.values]) {
      for (final key in ['pass_errors', 'technical_errors', 'suspensions_2min',
          'yellow_cards', 'red_cards', 'blue_cards']) {
        stats[key] = 0;
      }
    }
    for (final event in events) {
      final teamId = event['team_id'] as String?;
      final playerId = event['player_id'] as String?;
      if (teamId == null) continue;
      final key = switch (event['event_type']) {
        'pass_error' => 'pass_errors',
        'technical_error' => 'technical_errors',
        'suspension_2min' => 'suspensions_2min',
        'yellow_card' => 'yellow_cards',
        'red_card' => 'red_cards',
        'blue_card' => 'blue_cards',
        _ => null,
      };
      if (key == null) continue;
      final team = teamStats.putIfAbsent(teamId, () => {});
      team[key] = (team[key] as num? ?? 0) + 1;
      if (playerId != null) {
        if (goalkeepers.containsKey('$teamId::$playerId')) continue;
        final player = players.putIfAbsent('$teamId::$playerId', () => {
          'team_id': teamId,
          'player_id': playerId,
        });
        player[key] = (player[key] as num? ?? 0) + 1;
      }
    }
    final unnamedIds = players.values
        .where((p) => p['player_name'] == null)
        .map((p) => p['player_id'] as String)
        .toSet()
        .toList();
    if (unnamedIds.isNotEmpty) {
      final names = await _supabase.from('players')
          .select('id, full_name').inFilter('id', unnamedIds);
      final byId = {for (final row in names) row['id']: row['full_name']};
      for (final player in players.values) {
        player['player_name'] ??= byId[player['player_id']];
      }
    }
    for (final entry in teamStats.entries) {
      final teamShots = shots[entry.key] ?? [];
      final stats = entry.value;
      _setOriginStats(stats, teamShots);
      final goals = teamShots.where((s) => s['shot_result'] == 'goal').length;
      final endingShots = teamShots.where((s) =>
          const {'out', 'saved', 'post', 'blocked'}.contains(s['shot_result']) &&
          s['possession_retained'] != true).length;
      final turnovers = (stats['pass_errors'] as num? ?? 0) +
          (stats['technical_errors'] as num? ?? 0);
      final possessions = goals + endingShots + turnovers;
      stats['turnovers'] = turnovers;
      stats['possessions'] = possessions;
      stats['offensive_efficiency'] = possessions == 0 ? 0 : goals * 100 / possessions;
      stats['turnover_percentage'] = possessions == 0 ? 0 : turnovers * 100 / possessions;
      stats['shots_post'] = teamShots.where((s) => s['shot_result'] == 'post').length;
      stats['shots_saved'] = teamShots.where((s) => s['shot_result'] == 'saved').length;
      stats['shots_out'] = teamShots.where((s) => s['shot_result'] == 'out').length;
      stats['shots_blocked'] = teamShots.where((s) => s['shot_result'] == 'blocked').length;
    }
    for (final player in players.values) {
      final playerShots = (shots[player['team_id']] ?? [])
          .where((s) => s['player_id'] == player['player_id']).toList();
      _setOriginStats(player, playerShots);
      player['shots_post'] = playerShots.where((s) => s['shot_result'] == 'post').length;
      player['shots_saved'] = playerShots.where((s) => s['shot_result'] == 'saved').length;
      player['shots_out'] = playerShots.where((s) => s['shot_result'] == 'out').length;
      player['shots_blocked'] = playerShots.where((s) => s['shot_result'] == 'blocked').length;
    }

    for (final stats in teamStats.values) {
      _recalculatePercentages(stats, isGoalkeeper: false);
    }
    for (final stats in players.values) {
      _recalculatePercentages(stats, isGoalkeeper: false);
    }
    for (final stats in goalkeepers.values) {
      _recalculatePercentages(stats, isGoalkeeper: true);
    }

    return {
      'competition': competition,
      'teams': teams,
      'matches': matches,
      'team_stats': teamStats,
      'players': players,
      'goalkeepers': goalkeepers,
      'shots': shots,
    };
  }

  static String _gender(Map<String, dynamic> competition) {
    final gender = (competition['gender'] as String? ?? '').toLowerCase();
    final name = (competition['name'] as String? ?? '').toLowerCase();
    if (gender.contains('fem') || name.contains('femin')) return 'feminino';
    if (gender.contains('masc') || name.contains('mascul')) return 'masculino';
    return gender;
  }

  static void _setOriginStats(
    Map<String, dynamic> stats,
    List<Map<String, dynamic>> shots,
  ) {
    // Partition by the same origin zones shown in the scout court.
    final groups = <String, Set<int>>{
      '6m': {2, 3, 4},
      'wing': {1, 5},
      '9m': {7, 8, 9},
      '7m': {11},
    };
    stats['shots'] = shots.length;
    final goals = shots.where((s) => s['shot_result'] == 'goal').length;
    stats['goals'] = goals;
    stats['goals_scored'] = goals;
    for (final entry in groups.entries) {
      final group = shots.where((s) => entry.value.contains(s['zone_id']));
      stats['shots_${entry.key}'] = group.length;
      stats['goals_${entry.key}'] = group.where((s) => s['shot_result'] == 'goal').length;
    }
    final known = groups.values.expand((zones) => zones).toSet();
    final other = shots.where((s) => !known.contains(s['zone_id']));
    stats['shots_other'] = other.length;
    stats['goals_other'] = other.where((s) => s['shot_result'] == 'goal').length;
    for (final key in [...groups.keys, 'other']) {
      final count = stats['shots_$key'] as int;
      final scored = stats['goals_$key'] as int;
      stats['shot_percentage_$key'] = count == 0 ? 0 : scored * 100 / count;
    }
  }

  static void _addStats(
    Map<String, Map<String, dynamic>> aggregate,
    String key,
    Map<String, dynamic> row, {
    String? nameKey,
  }) {
    final current = aggregate.putIfAbsent(
      key,
      () => {
        if (nameKey != null) nameKey: row[nameKey],
        if (row['player_id'] != null) 'player_id': row['player_id'],
        if (row['player_number'] != null) 'player_number': row['player_number'],
        'team_id': row['team_id'],
        '_values': <String, num>{},
      },
    );
    final values = current['_values'] as Map<String, num>;
    for (final entry in row.entries) {
      final value = entry.value;
      if (value is num && entry.key != 'player_number') {
        values[entry.key] = (values[entry.key] ?? 0) + value;
      }
    }
    current.addAll(values);
  }

  static void _recalculatePercentages(
    Map<String, dynamic> stats, {
    required bool isGoalkeeper,
  }) {
    void setPercent(String name, String numerator, String denominator) {
      final total = stats[denominator] as num? ?? 0;
      final success = stats[numerator] as num? ?? 0;
      stats[name] = total == 0 ? 0 : success / total * 100;
    }

    if (isGoalkeeper) {
      setPercent('save_percentage', 'saves', 'shots_faced');
      setPercent('save_percentage_7m', 'saves_7m', 'shots_faced_7m');
      setPercent('save_percentage_9m', 'saves_9m', 'shots_faced_9m');
      return;
    }

    final goalsKey = stats.containsKey('goals_scored')
        ? 'goals_scored'
        : 'goals';
    setPercent('shot_percentage', goalsKey, 'shots');
    setPercent('shot_percentage_7m', 'goals_7m', 'shots_7m');
    setPercent('shot_percentage_9m', 'goals_9m', 'shots_9m');
    setPercent('shot_percentage_6m', 'goals_6m', 'shots_6m');
  }
}
