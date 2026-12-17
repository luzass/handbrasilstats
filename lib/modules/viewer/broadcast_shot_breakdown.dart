import 'package:flutter/material.dart';

import '../../models/match_goal_zone_breakdown_model.dart';
import '../../widgets/shot_goal_heatmap_court_widget.dart';

class BroadcastShotBreakdown extends StatefulWidget {
  final String teamId;
  final String teamName;
  final List<Map<String, dynamic>> shots;
  final List<Map<String, dynamic>> players;
  final List<Map<String, dynamic>> events;

  const BroadcastShotBreakdown({
    super.key,
    required this.teamId,
    required this.teamName,
    required this.shots,
    required this.players,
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
    final selected = names.containsKey(_playerId) ? _playerId : null;
    final teamShots = widget.shots.where((s) => s['team_id'] == widget.teamId &&
        s['deleted_at'] == null).toList();
    final playerShots = teamShots.where((s) => selected == null || s['player_id'] == selected).toList();
    final shots = playerShots.where((s) => _originZone == null || s['zone_id'] == _originZone).toList();
    int goals(Iterable<Map<String, dynamic>> list) => list.where((s) => s['shot_result'] == 'goal').length;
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
        _goalBreakdown(zone, shots, goals),
    ];
    const textStyle = TextStyle(color: Colors.white, fontWeight: FontWeight.w700);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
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
              DropdownMenuItem(value: entry.key, child: Text(entry.value, style: textStyle, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (id) => setState(() {
            _playerId = id == null || id.isEmpty ? null : id;
            _originZone = null;
          }),
        ),
        Text('${goals(playerShots)} gols / ${playerShots.length} chutes  |  '
            '${playerShots.isEmpty ? "0" : (goals(playerShots) * 100 / playerShots.length).toStringAsFixed(1)}%', style: textStyle),
        const SizedBox(height: 6),
        Wrap(spacing: 12, runSpacing: 4, children: [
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
              Text(shooting(playerShots.where((s) => group.$2.contains(s['zone_id']))), style: textStyle),
            ]),
          ),
        Wrap(spacing: 12, runSpacing: 4, children: [
          Text('Erros de passe: ${errors('pass_error')}', style: const TextStyle(color: Colors.white70)),
          Text('Erros técnicos: ${errors('technical_error')}', style: const TextStyle(color: Colors.white70)),
        ]),
        const SizedBox(height: 16),
        const Text('Mapa do gol', style: textStyle),
        const Text('Selecione uma zona da quadra para filtrar o mapa.', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 8),
        ShotGoalHeatmapCourtWidget(
          breakdown: goalBreakdown,
          isGoalkeeper: false,
          selectedShotZoneId: _originZone,
          onShotZoneSelected: (zone) => setState(() => _originZone = zone),
        ),
        const SizedBox(height: 8),
        const Text('6 m: Z01 a Z05  |  7 m: separado', style: TextStyle(color: Colors.white70)),
        const Wrap(spacing: 10, runSpacing: 4, children: [
          Text('Sem dados', style: TextStyle(color: Colors.white70)),
          Text('80%+ / 60%+ / 40%+ / 20%+ / abaixo de 20%', style: TextStyle(color: Colors.white70)),
        ]),
        Text('${goals(shots)} gols / ${shots.length} chutes na seleção', style: textStyle),
      ]),
    );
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

  Widget _originCard(int? zone, List<Map<String, dynamic>> shots,
      int Function(Iterable<Map<String, dynamic>>) goals) {
    final selected = _originZone == zone;
    final label = zone == null ? 'Geral' : zone == 11 ? '7 m' : 'Z${zone.toString().padLeft(2, '0')}';
    return InkWell(
      onTap: () => setState(() => _originZone = zone),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 86,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF16775D) : const Color(0xFF26323F),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? Colors.white70 : Colors.transparent),
        ),
        child: Column(children: [
          Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          Text('${goals(shots)} / ${shots.length}', style: const TextStyle(color: Colors.white70)),
        ]),
      ),
    );
  }

  Widget _cell(int zone, List<Map<String, dynamic>> shots, int Function(Iterable<Map<String, dynamic>>) goals) {
    final count = goals(shots);
    final ratio = shots.isEmpty ? 0.0 : count / shots.length;
    final color = shots.isEmpty ? const Color(0xFF26323F) :
        Color.lerp(const Color(0xFF75412F), const Color(0xFF16775D), ratio)!;
    return Container(
      margin: const EdgeInsets.all(2),
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
      child: Column(children: [
        Text('G${zone.toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        Text('$count / ${shots.length}', style: const TextStyle(color: Colors.white)),
      ]),
    );
  }
}
