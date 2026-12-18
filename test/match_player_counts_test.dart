import 'package:flutter_test/flutter_test.dart';
import 'package:handbrasil_stats_app/utils/match_player_counts.dart';

void main() {
  test('counts match shots once regardless of discipline events', () {
    final shots = [
      for (var i = 0; i < 12; i++)
        {
          'id': 's$i',
          'match_id': 'm',
          'team_id': 't',
          'player_id': 'p',
          'zone_id': 8,
          'shot_result': i < 6 ? 'goal' : 'saved',
        },
    ];
    final result = reconcileMatchPlayerCounts(
      matchId: 'm',
      players: [
        {'team_id': 't', 'player_id': 'p', 'shots': 60},
      ],
      shots: [
        ...shots,
        shots.first,
        {...shots.first, 'id': 'other', 'match_id': 'other'},
      ],
      events: [
        for (var i = 0; i < 5; i++)
          {
            'match_id': 'm',
            'team_id': 't',
            'player_id': 'p',
            'event_type': 'yellow_card',
          },
        {
          'match_id': 'other',
          'team_id': 't',
          'player_id': 'p',
          'event_type': 'red_card',
        },
      ],
    );
    expect(result.single['shots'], 12);
    expect(result.single['goals'], 6);
    expect(result.single['shot_percentage'], 50);
    expect(result.single['yellow_cards'], 5);
    expect(result.single['red_cards'], 0);
  });
}
