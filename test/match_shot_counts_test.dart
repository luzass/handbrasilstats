import 'package:flutter_test/flutter_test.dart';
import '../lib/utils/match_shot_counts.dart';

void main() {
  test('counts each event once and excludes other matches and deleted shots', () {
    final shots = <Map<String, dynamic>>[
      {'id': 'a', 'match_id': 'm', 'shot_result': 'goal'},
      {'id': 'a', 'match_id': 'm', 'shot_result': 'goal'},
      {'id': 'b', 'match_id': 'm', 'shot_result': 'saved'},
      {'id': 'c', 'match_id': 'other', 'shot_result': 'goal'},
      {'id': 'd', 'match_id': 'm', 'deleted_at': '2026-01-01'},
    ];
    final result = uniqueMatchShots(shots, 'm');
    expect(result.length, 2);
    expect(result.where((s) => s['shot_result'] == 'goal').length, 1);
  });
}
