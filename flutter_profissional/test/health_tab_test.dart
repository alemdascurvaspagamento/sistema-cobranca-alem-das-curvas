import 'package:coachflow_profissional/admin/health_tab.dart';
import 'package:coachflow_profissional/data/error_report.dart';
import 'package:coachflow_profissional/ui/cf_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Aba Saúde e Segurança do painel do administrador.
void main() {
  setUp(() => CF.useGoogleFonts = false);

  final now = DateTime(2026, 12, 1, 10, 30);
  Map<String, dynamic> data({String site = 'ok', DateTime? last}) => {
        'last_check': (last ?? now.subtract(const Duration(minutes: 3))).toUtc().toIso8601String(),
        'latest': [
          {'check_key': 'site', 'status': site, 'detail': 'Abriu em 0.6 s'},
          {'check_key': 'banco', 'status': 'ok', 'detail': 'Respondeu em 130 ms'},
          {'check_key': 'senhas_erradas', 'status': 'sem_dados', 'detail': 'Aguardando a chave de leitura do Supabase'},
        ],
        'history': [
          {'hour': '2026-12-01T12:00:00Z', 'worst': 1},
          {'hour': '2026-12-01T13:00:00Z', 'worst': 2},
        ],
        'errors': [
          {'message': 'Null check operator (agenda.dart:120)', 'n': 3, 'people': 2, 'platform': 'web', 'version': '1.0.4', 'last_at': '2026-12-01T13:00:00Z'},
        ],
      };

  Future<void> pump(WidgetTester t, Map<String, dynamic> d, {Size size = const Size(1200, 1800)}) async {
    await t.binding.setSurfaceSize(size);
    await t.pumpWidget(MaterialApp(
      theme: CF.theme(),
      home: Scaffold(body: SingleChildScrollView(child: HealthView(data: d, now: now))),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('Tudo verde mostra "Tudo bem" e cada item', (t) async {
    await pump(t, data());
    expect(find.text('Tudo bem'), findsWidgets);
    expect(find.text('Site no ar'), findsOneWidget);
    expect(find.text('Tentativas de senha errada'), findsOneWidget);
    expect(find.text('Aguardando a chave de leitura do Supabase'), findsOneWidget);
    expect(find.textContaining('Null check operator'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Um item vermelho deixa o semáforo vermelho', (t) async {
    await pump(t, data(site: 'critico'), size: const Size(390, 2200));
    expect(find.text('Agir agora'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('Verificação parada há mais de 15 min fica vermelha', (t) async {
    await pump(t, data(last: now.subtract(const Duration(minutes: 40))));
    expect(find.textContaining('não roda há mais de 15 minutos'), findsOneWidget);
  });

  test('O aviso de erro guarda só o lugar no código, não dados', () {
    final st = StackTrace.fromString('#0 Foo.bar (package:coachflow_profissional/screens/agenda.dart:120:5)');
    expect(ErrorReport.place(st), 'agenda.dart:120');
    expect(HealthTab.worst(['ok', 'atencao']), 'atencao');
    expect(ago(now.subtract(const Duration(minutes: 3)), now), 'há 3 min');
  });
}
