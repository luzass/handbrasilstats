import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../repositories/wa_team_report_repository.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_backdrop.dart';

class WaTeamReportsPage extends StatefulWidget {
  const WaTeamReportsPage({super.key});

  @override
  State<WaTeamReportsPage> createState() => _WaTeamReportsPageState();
}

class _WaTeamReportsPageState extends State<WaTeamReportsPage> {
  final _repository = WaTeamReportRepository();
  bool _isLoading = true;
  bool _isLoadingCompetition = false;
  bool _isGeneratingPdf = false;
  String? _errorMessage;
  String _genderFilter = 'feminino';
  List<Map<String, dynamic>> _competitions = [];
  Map<String, dynamic>? _selectedCompetition;
  Map<String, dynamic>? _reportData;
  List<Map<String, dynamic>> _matches = [];
  String? _selectedMatchId;

  List<Map<String, dynamic>> get _visibleCompetitions => _competitions
      .where((item) => _competitionGender(item) == _genderFilter)
      .toList();

  @override
  void initState() {
    super.initState();
    _loadCompetitions();
  }

  Future<void> _loadCompetitions() async {
    try {
      final competitions = await _repository.getCompetitions();
      if (!mounted) return;
      setState(() {
        _competitions = competitions;
        _isLoading = false;
      });

      final visibleCompetitions = _visibleCompetitions;
      final initial = visibleCompetitions.isNotEmpty
          ? visibleCompetitions.first
          : competitions.isNotEmpty
          ? competitions.first
          : null;
      if (initial != null) {
        _genderFilter = _competitionGender(initial);
        await _selectCompetition(initial);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Não foi possível carregar as competições: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _selectCompetition(Map<String, dynamic> competition) async {
    setState(() {
      _selectedCompetition = competition;
      _selectedMatchId = null;
      _matches = [];
      _isLoadingCompetition = true;
      _reportData = null;
      _errorMessage = null;
    });

    try {
      final data = await _repository.getCompetitionReport(
        competition: competition,
      );
      if (!mounted || _selectedCompetition?['id'] != competition['id'] ||
          _selectedMatchId != null) return;
      setState(() {
        _reportData = data;
        _matches = data['matches'] as List<Map<String, dynamic>>;
        _isLoadingCompetition = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Não foi possível carregar os dados da competição: $e';
        _isLoadingCompetition = false;
      });
    }
  }

  Future<void> _selectMatch(String? matchId) async {
    final competition = _selectedCompetition;
    if (competition == null) return;
    setState(() {
      _selectedMatchId = matchId;
      _isLoadingCompetition = true;
      _reportData = null;
      _errorMessage = null;
    });
    try {
      final data = await _repository.getCompetitionReport(
        competition: competition,
        matchId: matchId,
      );
      if (!mounted || _selectedCompetition?['id'] != competition['id'] ||
          _selectedMatchId != matchId) return;
      setState(() {
        _reportData = data;
        _isLoadingCompetition = false;
      });
    } catch (error) {
      if (!mounted || _selectedCompetition?['id'] != competition['id'] ||
          _selectedMatchId != matchId) return;
      setState(() {
        _errorMessage = 'Não foi possível carregar a partida: $error';
        _isLoadingCompetition = false;
      });
    }
  }

  String _matchLabel(Map<String, dynamic> match) =>
      '${_displayTeamName(_teamFromMatch(match, 'home_team'))} x '
      '${_displayTeamName(_teamFromMatch(match, 'away_team'))} | '
      '${_stage(match['match_stage'] as String?)}';

  Future<void> _createPdf(Map<String, dynamic> team) async {
    final data = _reportData;
    final competition = _selectedCompetition;
    if (data == null || competition == null || _isGeneratingPdf) return;

    setState(() => _isGeneratingPdf = true);
    try {
      final teamId = team['id'] as String;
      final name = _displayTeamName(team);
      final pdf = _buildPdf(reportData: data, teamId: teamId, teamName: name);
      final bytes = await pdf.save();
      final safeName = name
          .toLowerCase()
          .replaceAll(RegExp('[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_|_$'), '');
      final filename = 'relatorio_${_genderFilter}_${_selectedMatchId ?? 'geral'}_$safeName.pdf';
      final opened = await Printing.layoutPdf(
        name: filename,
        onLayout: (_) async => bytes,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            opened
                ? 'Na janela aberta, escolha "Salvar como PDF".'
                : 'Não foi possível abrir a janela para salvar o PDF.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Erro ao gerar o PDF: $error')));
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  pw.Document _buildPdf({
    required Map<String, dynamic> reportData,
    required String teamId,
    required String teamName,
  }) {
    final competition = reportData['competition'] as Map<String, dynamic>;
    final matches = (reportData['matches'] as List<Map<String, dynamic>>)
        .where(
          (match) =>
              match['home_team_id'] == teamId ||
              match['away_team_id'] == teamId,
        )
        .toList();
    final teamStats = _statsFor(reportData, 'team_stats', teamId);
    final players = _athletesFor(reportData, 'players', teamId);
    final goalkeepers = _athletesFor(reportData, 'goalkeepers', teamId);
    final shots = _shotsFor(reportData, teamId);
    final totalGoals = _teamGoalTotal(teamStats, players, shots);
    final totalShots = _num(teamStats['shots']);
    final pdf = pw.Document();
    final headerStyle = pw.TextStyle(
      fontSize: 9,
      color: PdfColors.white,
      fontWeight: pw.FontWeight.bold,
    );
    const cellStyle = pw.TextStyle(fontSize: 8.5);
    final headingStyle = pw.TextStyle(
      fontSize: 14,
      fontWeight: pw.FontWeight.bold,
      color: PdfColor.fromInt(0xFF0F766E),
    );

    pw.Widget table(List<String> headers, List<List<String>> rows) {
      if (rows.isEmpty) {
        return pw.Text('Sem dados registrados.');
      }
      return pw.TableHelper.fromTextArray(
        headers: headers,
        data: rows,
        headerStyle: headerStyle,
        cellStyle: cellStyle,
        headerDecoration: pw.BoxDecoration(color: PdfColor.fromInt(0xFF0F766E)),
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
        headerAlignment: pw.Alignment.centerLeft,
        cellAlignments: {
          for (var i = 1; i < headers.length; i++) i: pw.Alignment.center,
        },
      );
    }

    pw.Widget metricCard(String label, String value, int accent) => pw.Expanded(
      child: pw.Container(
        margin: const pw.EdgeInsets.only(right: 7),
        height: 52,
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromInt(0xFFF3F7F8),
          border: pw.Border(
            left: pw.BorderSide(color: PdfColor.fromInt(accent), width: 3),
          ),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(7)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromInt(0xFF10233F),
              ),
            ),
          ],
        ),
      ),
    );

    final shotSections = <pw.Widget>[];
    for (final player in players) {
      final playerId = player['player_id'] as String?;
      if (playerId == null) continue;
      final playerShots = shots
          .where((shot) => shot['player_id'] == playerId)
          .toList();
      if (playerShots.isEmpty) continue;
      final playerRows = _playerShotRows(playerId, playerShots);
      final playerGoals = playerShots.where(
        (shot) =>
            (shot['shot_result'] as String? ?? '').toLowerCase() == 'goal',
      );
      shotSections.add(pw.SizedBox(height: 10));
      shotSections.add(
        pw.Inseparable(child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [pw.Text(
          '${player['player_name'] as String? ?? 'Atleta'}  |  '
          '${playerGoals.length} gols em ${playerShots.length} arremessos',
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Container(
          width: double.infinity,
          height: 265,
          child: pw.SvgImage(
            svg: _teamCourtMapSvg(playerShots),
            fit: pw.BoxFit.contain,
          ),
        ),
        ],
        )),
      );
      shotSections.add(pw.SizedBox(height: 4));
      shotSections.add(
        table([
          'Zona de arremesso',
          'Zona do gol',
          'Chutes',
          'Gols',
          'Defesas',
          'Fora',
          'Trave',
          'Bloqueados',
        ], playerRows),
      );
    }

    String val(String key) => _number(teamStats[key]);
    List<List<String>> shootingRows(Map<String, dynamic> stats) {
      return [
        for (final entry in const [
          ('Geral', ''),
          ('6M', '_6m'),
          ('Pontas', '_wing'),
          ('9M', '_9m'),
          ('7M', '_7m'),
          ('Outras zonas / sem zona', '_other'),
        ])
          [
            entry.$1,
            _number(stats['shots${entry.$2}']),
            _number(stats['goals${entry.$2}']),
            _percent(stats['shot_percentage${entry.$2}']),
          ],
      ];
    }
    List<List<String>> detailRows(Map<String, dynamic> stats) => [
      ['Gols contra-ataque', _number(stats['counter_attack_goals'])],
      ['Fora', _number(stats['shots_out'])],
      ['Trave', _number(stats['shots_post'])],
      ['Defesas sofridas', _number(stats['shots_saved'])],
      ['Bloqueados', _number(stats['shots_blocked'])],
      ['Erros de passe', _number(stats['pass_errors'])],
      ['Erros técnicos', _number(stats['technical_errors'])],
    ];
    List<List<String>> disciplineRows(Map<String, dynamic> stats) => [
      ['2 minutos', _number(stats['suspensions_2min'] ?? stats['two_minutes'])],
      ['Amarelos', _number(stats['yellow_cards'])],
      ['Vermelhos', _number(stats['red_cards'])],
      ['Azuis', _number(stats['blue_cards'])],
    ];
    final teamShotPercentage = totalShots == 0
        ? '0,0%'
        : '${(totalGoals / totalShots * 100).toStringAsFixed(1).replaceAll('.', ',')}%';

    pdf.addPage(
      pw.MultiPage(
        maxPages: 200,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(bottom: 12),
          child: pw.Text(
            'HANDBRASIL STATS  |  ${competition['year'] ?? ''}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
        footer: (context) => pw.Container(
          alignment: pw.Alignment.center,
          margin: const pw.EdgeInsets.only(top: 12),
          child: pw.Text(
            'Página ${context.pageNumber} de ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
        build: (context) => [
          pw.Text(
            competition['name'] as String? ?? 'Competição',
            style: pw.TextStyle(
              fontSize: 19,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromInt(0xFF10233F),
            ),
          ),
          pw.SizedBox(height: 5),
          pw.Text(
            teamName,
            style: pw.TextStyle(
              fontSize: 15,
              color: PdfColor.fromInt(0xFF0F766E),
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            _selectedMatchId != null && matches.isNotEmpty
                ? 'Relatório da partida | ${_matchLabel(matches.first)}'
                : 'Relatório da equipe | ${matches.length} partidas cadastradas',
          ),
          pw.SizedBox(height: 18),
          pw.Text('Resumo do time', style: headingStyle),
          pw.SizedBox(height: 7),
          pw.Row(
            children: [
              metricCard('PARTIDAS', '${matches.length}', 0xFF0F766E),
              metricCard('CHUTES', val('shots'), 0xFF2878C8),
              metricCard('GOLS', _number(totalGoals), 0xFF37A66B),
              metricCard('APROVEITAMENTO', teamShotPercentage, 0xFFE6AD2D),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Text('Estatísticas gerais do time', style: headingStyle),
          pw.SizedBox(height: 7),
          table(['Arremessos', 'Chutes', 'Gols', 'Aprov.'], shootingRows(teamStats)),
          pw.SizedBox(height: 6),
          table(['Indicador', 'Total'], detailRows(teamStats)),
          pw.SizedBox(height: 6),
          table(['Disciplina do time', 'Total'], disciplineRows(teamStats)),
          pw.SizedBox(height: 6),
          table(['Posse', 'Total'], [
            ['Turnovers', val('turnovers')],
            ['Posses encerradas', val('possessions')],
            ['Eficiência ofensiva', _percent(teamStats['offensive_efficiency'])],
            ['Turnovers %', _percent(teamStats['turnover_percentage'])],
          ]),
          pw.SizedBox(height: 14),
          pw.Text('Mapa de arremessos', style: headingStyle),
          pw.SizedBox(height: 6),
          pw.Container(
            width: double.infinity,
            height: 330,
            child: pw.SvgImage(
              svg: _teamCourtMapSvg(shots),
              fit: pw.BoxFit.contain,
            ),
          ),
          pw.Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final entry in const <(String, int)>[
                ('Sem dados', 0xFFE6E8EC),
                ('80%+', 0xFF80C889),
                ('60%+', 0xFFA8D8AA),
                ('40%+', 0xFFFFF19B),
                ('20%+', 0xFFFFC76F),
                ('Abaixo de 20%', 0xFFEF9696),
              ])
                pw.Row(
                  mainAxisSize: pw.MainAxisSize.min,
                  children: [
                    pw.Container(
                      width: 9,
                      height: 9,
                      decoration: pw.BoxDecoration(
                        color: PdfColor.fromInt(entry.$2),
                        border: pw.Border.all(color: PdfColors.grey500),
                      ),
                    ),
                    pw.SizedBox(width: 3),
                    pw.Text(
                      entry.$1,
                      style: const pw.TextStyle(
                        fontSize: 7,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Text('Zonas de arremesso do time', style: headingStyle),
          pw.SizedBox(height: 7),
          table([
            'Zona de arremesso',
            'Zona do gol',
            'Chutes',
            'Gols',
            'Defesas',
            'Fora',
            'Trave',
            'Bloqueados',
          ], _playerShotRows(null, shots)),
          pw.SizedBox(height: 14),
          pw.Text('Partidas', style: headingStyle),
          pw.SizedBox(height: 7),
          table(
            ['Data', 'Fase', 'Mandante', 'Placar', 'Visitante', 'Status'],
            matches.map((match) {
              final home = _teamFromMatch(match, 'home_team');
              final away = _teamFromMatch(match, 'away_team');
              return [
                _date(match['match_datetime']),
                _stage(match['match_stage'] as String?),
                _displayTeamName(home),
                '${match['score_home'] ?? 0} x ${match['score_away'] ?? 0}',
                _displayTeamName(away),
                _status(match['status'] as String?),
              ];
            }).toList(),
          ),
          pw.SizedBox(height: 18),
          pw.Text('Atletas', style: headingStyle),
          pw.SizedBox(height: 7),
          if (players.isEmpty) pw.Text('Sem atletas registrados.'),
          for (final player in players) ...[
            pw.SizedBox(height: 10),
            pw.Text(player['player_name'] as String? ?? 'Atleta',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 5),
            table(['Arremessos', 'Chutes', 'Gols', 'Aprov.'], shootingRows(player)),
            pw.SizedBox(height: 4),
            table(['Indicador', 'Total'], detailRows(player)),
            pw.SizedBox(height: 4),
            table(['Disciplina', 'Total'], disciplineRows(player)),
          ],
          pw.SizedBox(height: 18),
          pw.Text('Goleiros', style: headingStyle),
          pw.SizedBox(height: 7),
          if (goalkeepers.isEmpty) pw.Text('Sem goleiros registrados.'),
          for (final keeper in goalkeepers) ...[
            pw.SizedBox(height: 8),
            pw.Inseparable(child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(keeper['goalkeeper_name'] as String? ?? 'Goleiro',
                  style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Container(height: 245, width: double.infinity,
                  child: pw.SvgImage(
                    svg: _teamCourtMapSvg(
                      (reportData['shots'] as Map<String, List<Map<String, dynamic>>>).values
                        .expand((list) => list)
                        .where((s) => s['goalkeeper_player_id'] == keeper['player_id']).toList(),
                      isGoalkeeper: true,
                    ),
                    fit: pw.BoxFit.contain,
                  ),
                ),
                pw.SizedBox(height: 5),
                table(['Arremessos', 'No alvo', 'Defesas', 'Gols sofridos', '% defesa'], [
                  for (final group in const [('Geral', ''), ('6M', '_6m'),
                    ('Pontas', '_wing'), ('9M', '_9m'), ('7M', '_7m'),
                    ('Contra-ataque', '_counter_attack')])
                    [group.$1, _number(keeper['shots_faced${group.$2}']),
                      _number(keeper['saves${group.$2}']),
                      _number(keeper['goals_conceded${group.$2}']),
                      _percent(keeper['save_percentage${group.$2}'])],
                ]),
              ],
            )),
            pw.SizedBox(height: 6),
            table([
              'Zona de arremesso', 'Zona do gol', 'Chutes', 'Gols sofridos',
              'Defesas', 'Fora', 'Trave', 'Bloqueados',
            ], _playerShotRows(null,
              (reportData['shots'] as Map<String, List<Map<String, dynamic>>>).values
                .expand((list) => list)
                .where((s) => s['goalkeeper_player_id'] == keeper['player_id'])
                .toList(),
            )),
          ],
          pw.SizedBox(height: 18),
          pw.Text('Zonas e destinos por atleta', style: headingStyle),
          pw.SizedBox(height: 7),
          if (shotSections.isEmpty)
            pw.Text('Nenhum arremesso individual foi registrado.')
          else
            ...shotSections,
        ],
      ),
    );
    return pdf;
  }

  String _teamCourtMapSvg(List<Map<String, dynamic>> shots, {bool isGoalkeeper = false}) {
    final goalStats = <int, Map<String, int>>{
      for (var id = 1; id <= 9; id++) id: {'shots': 0, 'goals': 0},
    };
    final shotZoneCounts = <int, int>{for (var id = 1; id <= 11; id++) id: 0};

    for (final shot in shots) {
      final result = (shot['shot_result'] as String? ?? '').toLowerCase();
      final goalZone = (shot['goal_zone_id'] as num?)?.toInt();
      if (goalZone != null && goalZone >= 1 && goalZone <= 9 &&
          (!isGoalkeeper || result == 'saved' || result == 'goal')) {
        goalStats[goalZone]!['shots'] = goalStats[goalZone]!['shots']! + 1;
        if (result == (isGoalkeeper ? 'saved' : 'goal')) {
          goalStats[goalZone]!['goals'] = goalStats[goalZone]!['goals']! + 1;
        }
      }

      final shotType = (shot['shot_type'] as String? ?? '').toLowerCase();
      final zone = shotType.contains('7')
          ? 11
          : (shot['zone_id'] as num?)?.toInt();
      if (zone != null && shotZoneCounts.containsKey(zone)) {
        shotZoneCounts[zone] = shotZoneCounts[zone]! + 1;
      }
    }

    const goalOrder = [1, 4, 7, 2, 5, 8, 3, 6, 9];
    const shotAnchors = <int, (int, int)>{
      1: (171, 306),
      5: (589, 306),
      10: (97, 356),
      6: (663, 356),
      2: (263, 330),
      3: (380, 382),
      4: (497, 330),
      9: (183, 452),
      8: (380, 473),
      7: (577, 452),
      11: (380, 286),
    };
    String goalColor(int zone) {
      final stats = goalStats[zone]!;
      if (stats['shots'] == 0) return '#E6E8EC';
      final percentage = stats['goals']! / stats['shots']! * 100;
      if (percentage >= 80) return '#80C889';
      if (percentage >= 60) return '#A8D8AA';
      if (percentage >= 40) return '#FFF19B';
      if (percentage >= 20) return '#FFC76F';
      return '#EF9696';
    }

    final svg = StringBuffer('''
<svg xmlns="http://www.w3.org/2000/svg" width="760" height="540" viewBox="0 0 760 540">
<rect width="760" height="540" rx="20" fill="#07152D"/>
<text x="380" y="34" text-anchor="middle" fill="#DCE6F4" font-family="Arial" font-size="15" font-weight="700">${isGoalkeeper ? 'MAPA DE DEFESAS' : 'DESTINO NO GOL'}</text>
''');

    const gridX = 150;
    const gridY = 68;
    const cellW = 153;
    const cellH = 58;
    for (var i = 0; i < 12; i++) {
      final x = 130 + i * 42;
      final color = i.isEven ? '#F6F7F9' : '#FF594F';
      svg.write('<rect x="$x" y="54" width="42" height="15" fill="$color"/>');
    }
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 3; col++) {
        final zone = goalOrder[row * 3 + col];
        final stats = goalStats[zone]!;
        final count = stats['shots']!;
        final percent = count == 0
            ? '-'
            : '${(stats['goals']! / count * 100).toStringAsFixed(0)}%';
        final x = gridX + col * cellW;
        final y = gridY + row * cellH;
        svg.write('''
<rect x="$x" y="$y" width="$cellW" height="$cellH" fill="${goalColor(zone)}" stroke="#FFFFFF" stroke-width="2"/>
<text x="${x + cellW / 2}" y="${y + 19}" text-anchor="middle" fill="#51617A" font-family="Arial" font-size="15" font-weight="700">G${zone.toString().padLeft(2, '0')}</text>
<text x="${x + cellW / 2}" y="${y + 36}" text-anchor="middle" fill="#51617A" font-family="Arial" font-size="12" font-weight="700">$percent</text>
<text x="${x + cellW / 2}" y="${y + 50}" text-anchor="middle" fill="#51617A" font-family="Arial" font-size="9">${isGoalkeeper ? 'Def: ' : 'Gol: '}${stats['goals']}   Ch: $count</text>
''');
      }
    }
    svg.write('''
<rect x="148" y="68" width="4" height="174" fill="#FF594F"/>
<rect x="607" y="68" width="4" height="174" fill="#FF594F"/>
<path d="M35 246 H725" stroke="#E7EDF7" stroke-width="4" stroke-linecap="round"/>
<path d="M166 246 C185 345 575 345 594 246 Z" fill="#1956B6" stroke="#E7EDF7" stroke-width="4"/>
<path d="M45 258 Q380 448 715 258" fill="none" stroke="#CCD6E5" stroke-width="3" stroke-dasharray="19 15"/>
<path d="M166 247 L34 485 M594 247 L726 485 M270 324 L205 488 M490 324 L555 488" fill="none" stroke="#E7EDF7" stroke-width="4" stroke-linecap="round"/>
<text x="380" y="522" text-anchor="middle" fill="#DCE6F4" font-family="Arial" font-size="15" font-weight="700">ORIGEM DO ARREMESSO</text>
''');

    for (final entry in shotAnchors.entries) {
      final zone = entry.key;
      final anchor = entry.value;
      final label = zone == 11 ? '7M' : 'Z${zone.toString().padLeft(2, '0')}';
      final count = shotZoneCounts[zone] ?? 0;
      svg.write('''
<rect x="${anchor.$1 - 39}" y="${anchor.$2 - 17}" width="78" height="34" rx="17" fill="#F7F9FC" stroke="#D7E0EC" stroke-width="1"/>
<text x="${anchor.$1}" y="${anchor.$2 + 5}" text-anchor="middle" fill="#10233F" font-family="Arial" font-size="13" font-weight="700">$label  $count</text>
''');
    }
    svg.write('</svg>');
    return svg.toString();
  }

  List<List<String>> _playerShotRows(
    String? playerId,
    List<Map<String, dynamic>> shots,
  ) {
    final byRoute = <String, Map<String, int>>{};
    final labelsByRoute = <String, (String, String)>{};
    for (final shot in shots) {
      if (playerId != null && shot['player_id'] != playerId) continue;
      final zoneId = (shot['zone_id'] as num?)?.toInt();
      final shotType = (shot['shot_type'] as String? ?? '').toLowerCase();
      final shotZone = shotType.contains('7')
          ? '7M'
          : zoneId == null
          ? 'Sem zona'
          : 'Z${zoneId.toString().padLeft(2, '0')}';
      final goalZoneId = (shot['goal_zone_id'] as num?)?.toInt();
      final goalZone = goalZoneId == null
          ? '-'
          : 'G${goalZoneId.toString().padLeft(2, '0')}';
      final route = '$shotZone->$goalZone';
      labelsByRoute[route] = (shotZone, goalZone);
      final counts = byRoute.putIfAbsent(
        route,
        () => {
          'shots': 0,
          'goal': 0,
          'saved': 0,
          'out': 0,
          'post': 0,
          'blocked': 0,
        },
      );
      counts['shots'] = counts['shots']! + 1;
      final result = (shot['shot_result'] as String? ?? '').toLowerCase();
      if (counts.containsKey(result)) counts[result] = counts[result]! + 1;
    }
    final routes = byRoute.keys.toList()..sort((a, b) => a.compareTo(b));
    return routes.map((route) {
      final labels = labelsByRoute[route]!;
      final counts = byRoute[route]!;
      return [
        labels.$1,
        labels.$2,
        '${counts['shots']}',
        '${counts['goal']}',
        '${counts['saved']}',
        '${counts['out']}',
        '${counts['post']}',
        '${counts['blocked']}',
      ];
    }).toList();
  }

  num _teamGoalTotal(
    Map<String, dynamic> teamStats,
    List<Map<String, dynamic>> players,
    List<Map<String, dynamic>> shots,
  ) {
    final goalsFromStats = _num(
      teamStats['goals_scored'] ?? teamStats['goals'],
    );
    final goalsFromPlayers = players.fold<num>(
      0,
      (total, player) => total + _num(player['goals']),
    );
    final goalsFromEvents = shots
        .where(
          (shot) =>
              (shot['shot_result'] as String? ?? '').toLowerCase() == 'goal',
        )
        .length;

    return [
      goalsFromStats,
      goalsFromPlayers,
      goalsFromEvents,
    ].reduce((highest, value) => value > highest ? value : highest);
  }

  Map<String, dynamic> _statsFor(
    Map<String, dynamic> data,
    String collection,
    String teamId,
  ) {
    final values = data[collection] as Map<String, Map<String, dynamic>>;
    return values[teamId] ?? const {};
  }

  List<Map<String, dynamic>> _athletesFor(
    Map<String, dynamic> data,
    String collection,
    String teamId,
  ) {
    final values = data[collection] as Map<String, Map<String, dynamic>>;
    return values.values.where((row) => row['team_id'] == teamId).toList()
      ..sort((a, b) {
        final nameKey = collection == 'players'
            ? 'player_name'
            : 'goalkeeper_name';
        return ((a[nameKey] as String?) ?? '').compareTo(
          (b[nameKey] as String?) ?? '',
        );
      });
  }

  List<Map<String, dynamic>> _shotsFor(
    Map<String, dynamic> data,
    String teamId,
  ) {
    final values = data['shots'] as Map<String, List<Map<String, dynamic>>>;
    return values[teamId] ?? const [];
  }

  Map<String, dynamic> _teamFromMatch(Map<String, dynamic> match, String key) {
    final team = match[key];
    return team is Map ? Map<String, dynamic>.from(team) : const {};
  }

  String _displayTeamName(Map<String, dynamic> team) {
    final shortName = (team['short_name'] as String?)?.trim();
    if (shortName != null && shortName.isNotEmpty) return shortName;
    return team['name'] as String? ?? 'Equipe';
  }

  String _competitionGender(Map<String, dynamic> competition) {
    final gender = (competition['gender'] as String? ?? '').toLowerCase();
    final name = (competition['name'] as String? ?? '').toLowerCase();
    if (gender.contains('fem') || name.contains('femin')) return 'feminino';
    if (gender.contains('masc') || name.contains('mascul')) return 'masculino';
    return 'feminino';
  }

  num _num(dynamic value) => value is num ? value : num.tryParse('$value') ?? 0;

  String _number(dynamic value) => '${_num(value).toInt()}';

  String _percent(dynamic value) =>
      '${_num(value).toStringAsFixed(1).replaceAll('.', ',')}%';

  String _date(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return date == null ? '-' : DateFormat('dd/MM/yy').format(date);
  }

  String _stage(String? value) {
    switch (value) {
      case 'classificatoria':
        return 'Class.';
      case 'final':
        return 'Final';
      case 'terceiro_lugar':
        return '3º lugar';
      default:
        return value ?? '-';
    }
  }

  String _status(String? value) {
    switch (value) {
      case 'finalizado':
        return 'Finalizado';
      case 'ao_vivo':
        return 'Ao vivo';
      default:
        return 'Agendado';
    }
  }

  Widget _teamShield(Map<String, dynamic> team) {
    final url = team['shield_url'] as String?;
    if (url == null || url.isEmpty) {
      return const Icon(
        Icons.shield_outlined,
        size: 34,
        color: AppThemeColors.primary,
      );
    }
    return Image.network(
      url,
      width: 46,
      height: 46,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => const Icon(
        Icons.shield_outlined,
        size: 34,
        color: AppThemeColors.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final competitions = _visibleCompetitions;
    final teams =
        (_reportData?['teams'] as Map<String, Map<String, dynamic>>?)?.values
            .toList() ??
        <Map<String, dynamic>>[];
    teams.sort((a, b) => _displayTeamName(a).compareTo(_displayTeamName(b)));

    return Scaffold(
      appBar: AppBar(title: const Text('Relatórios PDF')),
      body: AppBackdrop(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'feminino',
                          label: Text('Feminino'),
                        ),
                        ButtonSegment(
                          value: 'masculino',
                          label: Text('Masculino'),
                        ),
                      ],
                      selected: {_genderFilter},
                      onSelectionChanged: (values) {
                        setState(() {
                          _genderFilter = values.first;
                          _selectedCompetition = null;
                          _reportData = null;
                        });
                        final visibleCompetitions = _visibleCompetitions;
                        final competition = visibleCompetitions.isEmpty
                            ? null
                            : visibleCompetitions.first;
                        if (competition != null)
                          _selectCompetition(competition);
                      },
                    ),
                    const SizedBox(height: 14),
                    if (competitions.isNotEmpty)
                      DropdownButtonFormField<Map<String, dynamic>>(
                        value:
                            competitions.any(
                              (item) =>
                                  item['id'] == _selectedCompetition?['id'],
                            )
                            ? competitions.firstWhere(
                                (item) =>
                                    item['id'] == _selectedCompetition?['id'],
                              )
                            : competitions.first,
                        decoration: const InputDecoration(
                          labelText: 'Competição',
                        ),
                        items: competitions
                            .map(
                              (competition) => DropdownMenuItem(
                                value: competition,
                                child: Text(
                                  '${competition['name']} • ${competition['year'] ?? ''}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (competition) {
                          if (competition != null)
                            _selectCompetition(competition);
                        },
                      ),
                    const SizedBox(height: 14),
                    if (_matches.isNotEmpty) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey('${_selectedCompetition?['id']}:$_selectedMatchId'),
                        value: _selectedMatchId ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Partida do relatório'),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('Todas as partidas')),
                          for (final match in _matches)
                            DropdownMenuItem(
                              value: match['id'] as String,
                              child: Text(_matchLabel(match), overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (value) => _selectMatch(
                          value == null || value.isEmpty ? null : value,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_errorMessage != null)
                      Expanded(child: Center(child: Text(_errorMessage!)))
                    else if (competitions.isEmpty)
                      const Expanded(
                        child: Center(
                          child: Text(
                            'Não encontrei competições cadastradas para este filtro.',
                          ),
                        ),
                      )
                    else if (_isLoadingCompetition)
                      const Expanded(
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (teams.isEmpty)
                      const Expanded(
                        child: Center(
                          child: Text(
                            'Esta competição ainda não tem partidas cadastradas.',
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: ListView.separated(
                          itemCount: teams.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final team = teams[index];
                            return Card(
                              child: ListTile(
                                leading: _teamShield(team),
                                title: Text(
                                  _displayTeamName(team),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: const Text(
                                  'Relatório completo da equipe',
                                ),
                                trailing: FilledButton.icon(
                                  onPressed: _isGeneratingPdf
                                      ? null
                                      : () => _createPdf(team),
                                  icon: _isGeneratingPdf
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.download_outlined),
                                  label: Text(
                                    _isGeneratingPdf
                                        ? 'Preparando...'
                                        : 'Baixar PDF',
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
