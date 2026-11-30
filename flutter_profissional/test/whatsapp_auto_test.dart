import 'package:coachflow_profissional/billing/billing_engine.dart';
import 'package:coachflow_profissional/billing/billing_store.dart';
import 'package:coachflow_profissional/data/whatsapp_auto.dart';
import 'package:coachflow_profissional/profile/profession_profile.dart';
import 'package:coachflow_profissional/ui/cf_theme.dart';
import 'package:coachflow_profissional/ui/whatsapp_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mensagens automáticas no WhatsApp: resumo enviado ao banco e painel.
void main() {
  setUp(() {
    CF.useGoogleFonts = false;
    WhatsAppAuto.instance.clear();
    BillingStore.instance.seed(professionById('personal'), BillingModel.perSession);
  });

  test('O resumo traz atendimentos dos próximos dias e cobranças em aberto', () {
    final p = WhatsAppAuto.instance.buildPayload();
    expect(p['v'], 1);
    final sessions = p['sessions']! as List;
    final charges = p['charges']! as List;
    final store = BillingStore.instance;
    final today = store.today;
    var expected = 0;
    for (var i = 0; i < 8; i++) {
      final day = DateTime(today.year, today.month, today.day + i);
      expected += store.sessionsOn(day).where((e) => store.happens(e.$2.outcome)).length;
    }
    expect(sessions.length, expected);
    for (final s in sessions.cast<Map>()) {
      expect(s.keys, containsAll(['c', 'n', 'p', 'd', 't']));
    }
    for (final c in charges.cast<Map>()) {
      expect((c['sum'] as String).isNotEmpty, isTrue, reason: 'leva o resumo do mês, como a cobrança do app');
      expect((c['sum'] as String).contains('\n'), isFalse, reason: 'a Meta não aceita quebra de linha');
      expect(c['pay'], isA<String>());
      expect((c['v'] as num) > 0, isTrue, reason: 'só entra cobrança com valor em aberto');
      final due = DateTime.parse(c['due'] as String);
      expect(due.isAfter(DateTime(today.year, today.month, today.day - 21)), isTrue);
      expect(due.isBefore(DateTime(today.year, today.month, today.day + 11)), isTrue);
    }
    // Cada responsável/cliente aparece uma vez por mês.
    final keys = [for (final c in charges.cast<Map>()) '${c['k']}|${c['ref']}'];
    expect(keys.toSet().length, keys.length);
  });

  for (final size in const [Size(390, 900), Size(1400, 1000)]) {
    testWidgets('Painel do WhatsApp: desligado mostra só a chave e o teste (${size.width.toInt()} px)', (tester) async {
      await tester.binding.setSurfaceSize(size);
      WhatsAppAuto.instance
        ..allowed = true
        ..loaded = true
        ..enabled = false;
      await tester.pumpWidget(MaterialApp(
        theme: CF.theme(),
        home: const Scaffold(body: SingleChildScrollView(child: WhatsAppAutoPanel())),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Mensagens automáticas no WhatsApp'), findsOneWidget);
      expect(find.text('Ligar mensagens automáticas'), findsOneWidget);
      expect(find.text('Confirmar a aula na véspera'), findsNothing);
      expect(find.text('Mandar teste'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Painel do WhatsApp: ligado mostra as opções (${size.width.toInt()} px)', (tester) async {
      await tester.binding.setSurfaceSize(size);
      WhatsAppAuto.instance
        ..allowed = true
        ..loaded = true
        ..enabled = true;
      await tester.pumpWidget(MaterialApp(
        theme: CF.theme(),
        home: const Scaffold(body: SingleChildScrollView(child: WhatsAppAutoPanel())),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Confirmar a aula na véspera'), findsOneWidget);
      expect(find.text('Lembrar antes do vencimento'), findsOneWidget);
      expect(find.text('Clientes que não recebem'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Painel some para quem não é conta de teste', (tester) async {
    WhatsAppAuto.instance
      ..allowed = false
      ..loaded = true;
    await tester.pumpWidget(MaterialApp(theme: CF.theme(), home: const Scaffold(body: WhatsAppAutoPanel())));
    expect(find.text('Mensagens automáticas no WhatsApp'), findsNothing);
  });
}
