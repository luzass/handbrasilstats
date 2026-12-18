import 'match_shot_counts.dart';

// Count shots and discipline independently to avoid multiplying shots by cards.
List<Map<String, dynamic>> reconcileMatchPlayerCounts({
  required String matchId,
  required List<Map<String, dynamic>> players,
  required List<Map<String, dynamic>> shots,
  required List<Map<String, dynamic>> events,
}) {
  final validShots = uniqueMatchShots(shots, matchId);
  final seen = <String>{};
  return players
      .where(
        (player) => seen.add("${player['team_id']}:${player['player_id']}"),
      )
      .map((player) {
        bool samePlayer(Map<String, dynamic> row) =>
            row['team_id'] == player['team_id'] &&
            row['player_id'] == player['player_id'];
        final attempts = validShots.where(samePlayer).toList();
        final discipline = events.where(
          (event) =>
              event['match_id'] == matchId &&
              event['deleted_at'] == null &&
              samePlayer(event),
        );
        int count(bool Function(Map<String, dynamic>) test) =>
            attempts.where(test).length;
        bool goal(Map<String, dynamic> shot) => shot['shot_result'] == 'goal';
        bool nine(Map<String, dynamic> shot) =>
            const [7, 8, 9].contains(shot['zone_id']);
        bool seven(Map<String, dynamic> shot) => shot['zone_id'] == 11;
        double percentage(int goals, int total) =>
            total == 0 ? 0 : (100 * goals / total * 100).round() / 100;
        final goals = count(goal);
        final shots9 = count(nine);
        final goals9 = count((s) => nine(s) && goal(s));
        final shots7 = count(seven);
        final goals7 = count((s) => seven(s) && goal(s));
        int cards(String type) =>
            discipline.where((e) => e['event_type'] == type).length;
        return {
          ...player,
          'shots': attempts.length,
          'goals': goals,
          'shot_percentage': percentage(goals, attempts.length),
          'shots_9m': shots9,
          'goals_9m': goals9,
          'shot_percentage_9m': percentage(goals9, shots9),
          'shots_7m': shots7,
          'goals_7m': goals7,
          'shot_percentage_7m': percentage(goals7, shots7),
          'counter_attack_goals': count(
            (s) => goal(s) && s['attack_context'] == 'contra_ataque',
          ),
          'shots_out': count((s) => s['shot_result'] == 'out'),
          'shots_blocked': count((s) => s['shot_result'] == 'blocked'),
          'suspensions_2min': cards('suspension_2min'),
          'yellow_cards': cards('yellow_card'),
          'red_cards': cards('red_card'),
          'blue_cards': cards('blue_card'),
        };
      })
      .toList();
}
