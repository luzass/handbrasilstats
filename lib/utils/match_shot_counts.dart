List<Map<String, dynamic>> uniqueMatchShots(
  Iterable<Map<String, dynamic>> shots,
  String matchId,
) {
  final seen = <String>{};
  return shots.where((shot) {
    if (shot['match_id'] != matchId || shot['deleted_at'] != null) return false;
    final id = shot['id'] as String?;
    return id == null || seen.add(id);
  }).toList();
}
