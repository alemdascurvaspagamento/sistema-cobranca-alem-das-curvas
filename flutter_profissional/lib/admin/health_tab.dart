import 'package:flutter/material.dart';

import '../ui/cf_theme.dart';
import '../ui/widgets.dart';
import 'admin_api.dart';
import 'admin_widgets.dart';

/// Aba "Saúde e Segurança" do painel do administrador.
///
/// Mostra o semáforo geral, a última verificação de cada item (feita a cada
/// 5 minutos pela função cf-health), as últimas 24 horas e os erros mais comuns
/// do app. Só leitura.
class HealthTab extends StatelessWidget {
  const HealthTab({super.key, required this.api});
  final AdminApi api;

  /// Nome de cada verificação, em linguagem simples, na ordem em que aparecem.
  static const names = <String, String>{
    'site': 'Site no ar',
    'banco': 'Banco de dados',
    'rotinas': 'Rotinas automáticas',
    'erros_app': 'Erros no app',
    'limite_banco': 'Espaço do banco',
    'senhas_erradas': 'Tentativas de senha errada',
    'administradores': 'Administradores',
    'protecao_tabelas': 'Proteção das tabelas',
  };

  static (Color, Color, String) look(String status) => switch (status) {
        'critico' => (CF.red, CF.redBg, 'Agir agora'),
        'atencao' => (CF.amber, CF.amberBg, 'Atenção'),
        'ok' => (CF.green, CF.greenBg, 'Tudo bem'),
        _ => (CF.muted, CF.bg, 'Sem dados'),
      };

  static String worst(Iterable<String> statuses) {
    if (statuses.contains('critico')) return 'critico';
    if (statuses.contains('atencao')) return 'atencao';
    if (statuses.contains('ok')) return 'ok';
    return 'sem_dados';
  }

  @override
  Widget build(BuildContext context) => AsyncBlock<Map<String, dynamic>>(
        load: api.health,
        builder: (context, h) => HealthView(data: h, now: DateTime.now()),
      );
}

/// "há 3 min", "há 2 h", "ontem"...
String ago(DateTime? d, DateTime now) {
  if (d == null) return 'nunca';
  final m = now.difference(d).inMinutes;
  if (m < 1) return 'agora';
  if (m < 60) return 'há $m min';
  if (m < 24 * 60) return 'há ${m ~/ 60} h';
  return sinceText(d, now);
}

/// O conteúdo da aba, separado para poder ser testado sem banco.
class HealthView extends StatelessWidget {
  const HealthView({super.key, required this.data, required this.now});
  final Map<String, dynamic> data;
  final DateTime now;

  List<Map<String, dynamic>> _list(String k) =>
      (data[k] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  @override
  Widget build(BuildContext context) {
    final latest = {for (final c in _list('latest')) '${c['check_key']}': c};
    final history = _list('history');
    final errors = _list('errors');
    final lastCheck = DateTime.tryParse('${data['last_check'] ?? ''}')?.toLocal();
    final stale = lastCheck == null || now.difference(lastCheck).inMinutes > 15;
    final overall = stale ? 'critico' : HealthTab.worst(latest.values.map((c) => '${c['status']}'));
    final (fg, bg, word) = HealthTab.look(overall);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Semáforo geral.
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Container(width: 22, height: 22, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(word, style: CF.body(20, weight: FontWeight.w800, color: CF.ink)),
              Text(
                stale
                    ? 'A verificação automática não roda há mais de 15 minutos.'
                    : 'Última verificação: ${ago(lastCheck, now)}. Roda sozinha a cada 5 minutos.',
                style: CF.body(14, color: CF.muted),
              ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      // Cada item.
      Panel(
        icon: Icons.monitor_heart_rounded,
        color: CF.blue,
        title: 'Situação de cada item',
        child: Column(children: [
          for (final e in HealthTab.names.entries)
            _CheckRow(name: e.value, check: latest[e.key]),
        ]),
      ),
      const SizedBox(height: 14),
      // Últimas 24 horas.
      Panel(
        icon: Icons.timeline_rounded,
        color: CF.blue,
        title: 'Últimas 24 horas',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Cada quadrado é uma hora, com a pior situação daquela hora.', style: CF.body(13.5, color: CF.muted)),
          const SizedBox(height: 10),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final hr in history)
              Tooltip(
                message: '${DateTime.tryParse('${hr['hour']}')?.toLocal().hour ?? ''}h',
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: HealthTab.look(switch ((hr['worst'] as num?)?.toInt() ?? 0) {
                      3 => 'critico',
                      2 => 'atencao',
                      1 => 'ok',
                      _ => 'sem_dados',
                    }).$1,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            if (history.isEmpty) Text('Ainda sem histórico.', style: CF.body(14, color: CF.muted)),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      // Erros mais comuns.
      Panel(
        icon: Icons.bug_report_rounded,
        color: CF.amber,
        title: 'Erros do app nos últimos 7 dias',
        child: errors.isEmpty
            ? Text('Nenhum erro registrado.', style: CF.body(14.5, color: CF.muted))
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final e in errors)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${e['message']}',
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: CF.body(14.5, weight: FontWeight.w600)),
                      Text(
                        '${e['n']} vez(es) · ${e['people']} pessoa(s) · ${e['platform'] ?? ''} ${e['version'] ?? ''}'
                        ' · última ${ago(DateTime.tryParse('${e['last_at'] ?? ''}')?.toLocal(), now)}',
                        style: CF.body(13, color: CF.muted),
                      ),
                    ]),
                  ),
              ]),
      ),
    ]);
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.name, required this.check});
  final String name;
  final Map<String, dynamic>? check;

  @override
  Widget build(BuildContext context) {
    final status = '${check?['status'] ?? 'sem_dados'}';
    final (fg, bg, word) = HealthTab.look(status);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Container(width: 12, height: 12, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: CF.body(15, weight: FontWeight.w700)),
            Text('${check?['detail'] ?? 'Ainda sem verificação'}', style: CF.body(13.5, color: CF.muted)),
          ]),
        ),
        const SizedBox(width: 8),
        StatusChip(word, fg: fg, bg: bg),
      ]),
    );
  }
}
