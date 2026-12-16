import 'package:flutter/material.dart';

class BroadcastShotBreakdown extends StatefulWidget {
  final String teamId;
  final String teamName;
  final List<Map<String, dynamic>> shots;
  final List<Map<String, dynamic>> players;

  const BroadcastShotBreakdown({
    super.key,
    required this.teamId,
    required this.teamName,
    required this.shots,
    required this.players,
  });

  @override
  State<BroadcastShotBreakdown> createState() => _BroadcastShotBreakdownState();
}

class _BroadcastShotBreakdownState extends State<BroadcastShotBreakdown> {
  String? _playerId;
  static const _zoneOrder = [1, 4, 7, 2, 5, 8, 3, 6, 9];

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
    final shots = teamShots.where((s) => selected == null || s['player_id'] == selected).toList();
    int goals(Iterable<Map<String, dynamic>> list) => list.where((s) => s['shot_result'] == 'goal').length;
    final origins = <int, List<Map<String, dynamic>>>{};
    for (final shot in shots) {
      final zone = (shot['zone_id'] as num?)?.toInt();
      if (zone != null) origins.putIfAbsent(zone, () => []).add(shot);
    }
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
          onChanged: (id) => setState(() => _playerId = id == null || id.isEmpty ? null : id),
        ),
        Text('${goals(shots)} gols / ${shots.length} chutes  |  '
            '${shots.isEmpty ? "0" : (goals(shots) * 100 / shots.length).toStringAsFixed(1)}%', style: textStyle),
        const SizedBox(height: 6),
        Wrap(spacing: 12, runSpacing: 4, children: [
          for (final result in const [('saved', 'Defesas'), ('out', 'Fora'), ('post', 'Trave'), ('blocked', 'Bloqueados')])
            Text('${result.$2}: ${shots.where((s) => s['shot_result'] == result.$1).length}',
                style: const TextStyle(color: Colors.white70)),
        ]),
        const SizedBox(height: 16),
        const Text('Destino no gol', style: textStyle),
        const SizedBox(height: 8),
        for (var row = 0; row < 3; row++)
          Row(children: [
            for (var col = 0; col < 3; col++)
              Expanded(child: _cell(_zoneOrder[row * 3 + col], shots.where((s) => s['goal_zone_id'] == _zoneOrder[row * 3 + col]).toList(), goals)),
          ]),
        const SizedBox(height: 16),
        const Text('Origem dos arremessos', style: textStyle),
        if (origins.isEmpty) const Text('Sem arremessos com zona registrada.', style: TextStyle(color: Colors.white60)),
        for (final zone in origins.keys.toList()..sort())
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('${zone == 11 ? "7m" : "Z${zone.toString().padLeft(2, '0')}"}: '
                '${goals(origins[zone]!)} gols / ${origins[zone]!.length} chutes', style: const TextStyle(color: Colors.white70)),
          ),
      ]),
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
