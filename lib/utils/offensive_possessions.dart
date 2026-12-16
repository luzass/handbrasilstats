class OffensivePossessions {
  final int goals;
  final int endingShots;
  final int passErrors;
  final int technicalErrors;

  const OffensivePossessions(
    this.goals,
    this.endingShots,
    this.passErrors,
    this.technicalErrors,
  );

  factory OffensivePossessions.fromEvents(
    String teamId,
    List<Map<String, dynamic>> shots,
    List<Map<String, dynamic>> events,
  ) {
    var goals = 0;
    var endingShots = 0;
    var passErrors = 0;
    var technicalErrors = 0;
    for (final shot in shots.where((s) => s['team_id'] == teamId)) {
      final result = shot['shot_result'];
      if (result == 'goal') {
        goals++;
      } else if (const {'out', 'saved', 'post', 'blocked'}.contains(result) &&
          shot['possession_retained'] != true) {
        endingShots++;
      }
    }
    for (final event in events.where((e) => e['team_id'] == teamId)) {
      if (event['event_type'] == 'pass_error') passErrors++;
      if (event['event_type'] == 'technical_error') technicalErrors++;
    }
    return OffensivePossessions(
      goals,
      endingShots,
      passErrors,
      technicalErrors,
    );
  }

  int get turnovers => passErrors + technicalErrors;
  int get total => goals + endingShots + turnovers;
  double get efficiency => total == 0 ? 0 : goals * 100 / total;
  double get turnoverPercentage => total == 0 ? 0 : turnovers * 100 / total;
}
