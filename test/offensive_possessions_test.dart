import 'package:flutter_test/flutter_test.dart';
import 'package:handbrasil_stats_app/utils/offensive_possessions.dart';

void main() {
  test('counts endings and turnovers, not recovered shots or other teams', () {
    final stats = OffensivePossessions.fromEvents(
      'a',
      [
        {'team_id': 'a', 'shot_result': 'goal'},
        {'team_id': 'a', 'shot_result': 'saved', 'possession_retained': true},
        {'team_id': 'a', 'shot_result': 'post'},
        {'team_id': 'a', 'shot_result': 'blocked'},
        {'team_id': 'a', 'shot_result': 'out'},
        {'team_id': 'b', 'shot_result': 'goal'},
      ],
      [
        {'team_id': 'a', 'event_type': 'pass_error'},
        {'team_id': 'a', 'event_type': 'technical_error'},
        {'team_id': 'a', 'event_type': 'yellow_card'},
        {'team_id': 'b', 'event_type': 'pass_error'},
      ],
    );
    expect(stats.total, 6);
    expect(stats.turnovers, 2);
    expect(stats.efficiency, closeTo(100 / 6, 0.001));
  });

  test('empty data has zero percentages', () {
    final stats = OffensivePossessions.fromEvents('a', [], []);
    expect(stats.total, 0);
    expect(stats.turnoverPercentage, 0);
  });
}
