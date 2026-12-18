import 'package:flutter/material.dart';

import '../../models/match_goal_zone_breakdown_model.dart';
import '../../widgets/shot_goal_heatmap_court_widget.dart';
import '../../utils/match_shot_counts.dart';

class BroadcastShotBreakdown extends StatefulWidget {
  final String teamId;
  final String matchId;
  final String teamName;
  final List<Map<String, dynamic>> shots;
  final List<Map<String, dynamic>> players;
  final List<Map<String, dynamic>> goalkeepers;
  final List<Map<String, dynamic>> events;

  const BroadcastShotBreakdown({
    super.key,
    required this.teamId,
    required this.matchId,
    required this.teamName,
    required this.shots,
    required this.players,
    required this.goalkeepers,
    required this.events,
  });

  @override
  State<BroadcastShotBreakdown> createState() => _BroadcastShotBreakdownState();
}

class _BroadcastShotBreakdownState extends State<BroadcastShotBreakdown> {
  String? _playerId;
  int? _originZone;

  @override
  Widget build(BuildContext context) {
    final names = <String, String>{};
    for (final player in widget.players.where((p) => p['team_id'] == widget.teamId)) {
      final id = player['player_id'] as String?;
      if (id != null) names[id] = player['player_name'] as String? ?? 'Atleta';
    }
    final keepers = <String, String>{};
    for (final keeper in widget.goalkeepers.where((p) => p['team_id'] == widget.teamId)) {
      final id = keeper['player_id'] as String?;
      if (id != null) {
        keepers['keeper:$id'] = keeper['goalkeeper_name'] as String? ?? 'Goleiro';
        names.remove(id);
      }
    }
    final keeperIds = keepers.keys.map((key) => key.substring(7)).toSet();
    if (keepers.isNotEmpty) keepers['keeper:all'] = 'Goleiros da equipe';
    names.addAll(keepers);
    final selected = names.containsKey(_playerId) ? _playerId : null;
    final isKeeper = selected?.startsWith('keeper:') ?? false;
    final keeperId = isKeeper ? selected!.substring(7) : null;
    final teamShots = uniqueMatchShots(widget.shots, widget.matchId).where((s) => (isKeeper
        ? (keeperId == 'all' ? keeperIds.contains(s['goalkeeper_player_id']) : s['goalkeeper_player_id'] == keeperId) && s['team_id'] != widget.teamId
        : s['team_id'] == widget.teamId) &&
        s['deleted_at'] == null).toList();
    final playerShots = teamShots.where((s) => isKeeper || selected == null || s['player_id'] == selected).toList();
    final shots = playerShots.where((s) => _originZone == null || s['zone_id'] == _originZone).toList();
    int goals(Iterable<Map<String, dynamic>> list) => list.where((s) => s['shot_result'] == 'goal').length;
    int saves(Iterable<Map<String, dynamic>> list) => list.where((s) => s['shot_result'] == 'saved').length;
    final teamEvents = widget.events.where((e) => e['team_id'] == widget.teamId &&
        e['deleted_at'] == null && (selected == null || e['player_id'] == selected));
    int errors(String type) => teamEvents.where((e) => e['event_type'] == type).length;
    String shooting(Iterable<Map<String, dynamic>> group) {
      final count = group.length;
      final scored = goals(group);
      return '$scored / $count (${count == 0 ? "0" : (scored * 100 / count).toStringAsFixed(1)}%)';
    }
    final goalBreakdown = [
      for (var zone = 1; zone <= 9; zone++)
        _goalBreakdown(zone, isKeeper ? shots.where((s) =>
            const {'goal', 'saved'}.contains(s['shot_result'])).toList() : shots,
            isKeeper ? saves : goals),
    ];
    const textStyle = TextStyle(color: Colors.white, fontWeight: FontWeight.w700);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFF171C23), borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.teamName, style: textStyle.copyWith(fontSize: 21)),
        const SizedBox(height: 10),
        DropdownButton<String>(
          isExpanded: true,
          dropdownColor: const Color(0xFF26323F),
          value: selected ?? '',
          items: [
            const DropdownMenuItem(value: '', child: Text('Equipe geral', style: textStyle)),
            for (final entry in names.entries)
              DropdownMenuItem(value: entry.key, child: Text(
                entry.key.startsWith('keeper:') && entry.key != 'keeper:all' ? 'Goleiro: ${entry.value}' : entry.value,
                style: textStyle, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (id) => setState(() {
            _playerId = id == null || id.isEmpty ? null : id;
            _originZone = null;
          }),
        ),
        if (isKeeper)
          Text('${saves(playerShots)} defesas / ${saves(playerShots) + goals(playerShots)} no alvo  |  '
            '${saves(playerShots) + goals(playerShots) == 0 ? "0" : (saves(playerShots) * 100 / (saves(playerShots) + goals(playerShots))).toStringAsFixed(1)}%', style: textStyle)
        else
          Text('${goals(playerShots)} gols / ${playerShots.length} chutes  |  '
            '${playerShots.isEmpty ? "0" : (goals(playerShots) * 100 / playerShots.length).toStringAsFixed(1)}%', style: textStyle),
        const SizedBox(height: 6),
        if (!isKeeper) Wrap(spacing: 12, runSpacing: 4, children: [
          for (final result in const [('saved', 'Defesas'), ('out', 'Fora'), ('post', 'Trave'), ('blocked', 'Bloqueados')])
            Text('${result.$2}: ${playerShots.where((s) => s['shot_result'] == result.$1).length}',
                style: const TextStyle(color: Colors.white70)),
        ]),
        const SizedBox(height: 10),
        for (final group in const [
          ('6M (inclui pontas)', {1, 2, 3, 4, 5}),
          ('9M', {7, 8, 9}),
          ('7M', {11}),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Expanded(child: Text(group.$1, style: const TextStyle(color: Colors.white70))),
              if (isKeeper)
                Text(_saveRate(playerShots.where((s) => group.$2.contains(s['zone_id']))), style: textStyle)
              else
                Text(shooting(playerShots.where((s) => group.$2.contains(s['zone_id']))), style: textStyle),
            ]),
          ),
        if (!isKeeper) Wrap(spacing: 12, runSpacing: 4, children: [
          Text('Erros de passe: ${errors('pass_error')}', style: const TextStyle(color: Colors.white70)),
          Text('Erros técnicos: ${errors('technical_error')}', style: const TextStyle(color: Colors.white70)),
        ]),
        const SizedBox(height: 16),
        const Text('Mapa do gol', style: textStyle),
        const Text('Selecione uma zona da quadra para filtrar o mapa.', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 8),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ShotGoalHeatmapCourtWidget(
              breakdown: goalBreakdown,
              isGoalkeeper: isKeeper,
              selectedShotZoneId: _originZone,
              onShotZoneSelected: (zone) => setState(() => _originZone = zone),
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text('6 m: Z01 a Z05  |  7 m: separado', style: TextStyle(color: Colors.white70)),
        const Wrap(spacing: 10, runSpacing: 4, children: [
          Text('Sem dados', style: TextStyle(color: Colors.white70)),
          Text('80%+ / 60%+ / 40%+ / 20%+ / abaixo de 20%', style: TextStyle(color: Colors.white70)),
        ]),
        Text(isKeeper ? '${_saveRate(shots)} defesas na seleção'
            : '${goals(shots)} gols / ${shots.length} chutes na seleção', style: textStyle),
      ]),
    );
  }

  String _saveRate(Iterable<Map<String, dynamic>> shots) {
    final saves = shots.where((s) => s['shot_result'] == 'saved').length;
    final faced = saves + shots.where((s) => s['shot_result'] == 'goal').length;
    return '$saves / $faced (${faced == 0 ? "0" : (saves * 100 / faced).toStringAsFixed(1)}%)';
  }

  MatchGoalZoneBreakdownModel _goalBreakdown(
    int zone,
    List<Map<String, dynamic>> shots,
    int Function(Iterable<Map<String, dynamic>>) goals,
  ) {
    final inZone = shots.where((shot) => shot['goal_zone_id'] == zone).toList();
    final totalGoals = goals(inZone);
    return MatchGoalZoneBreakdownModel(
      goalZoneId: zone,
      totalShots: inZone.length,
      totalGoals: totalGoals,
      totalSaves: inZone.where((shot) => shot['shot_result'] == 'saved').length,
      percentage: inZone.isEmpty ? 0 : totalGoals * 100 / inZone.length,
    );
  }

}
