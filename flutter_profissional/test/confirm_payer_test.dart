import 'package:coachflow_profissional/billing/billing_engine.dart';
import 'package:coachflow_profissional/billing/billing_store.dart';
import 'package:coachflow_profissional/profile/profession_profile.dart';
import 'package:coachflow_profissional/secretary/sala_screen.dart';
import 'package:coachflow_profissional/ui/cf_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Para quem vai a confirmação de aula quando outra pessoa paga.
void main() {
  setUp(() {
    CF.useGoogleFonts = false;
    BillingStore.instance.seed(professionById('personal'), BillingModel.perSession);
  });

  test('Confirmação vai para o cliente, ou para quem paga quando o cadastro pede', () {
    final store = BillingStore.instance;
    store.savePlan(const StudentPlan(id: 'mae', name: 'Carla Mãe', rate: 100, phone: '11911112222'));
    store.savePlan(const StudentPlan(id: 'filho', name: 'Pedro', rate: 100, phone: '11933334444', payerId: 'mae'));
    final filho = store.activePlans.firstWhere((p) => p.id == 'filho');
    expect(store.confirmPhone(filho), '11933334444', reason: 'padrão: o próprio cliente');
    expect(store.phoneSameAsPayer(filho), isFalse);

    store.savePlan(filho.copyWith(confirmPayer: true));
    final agora = store.activePlans.firstWhere((p) => p.id == 'filho');
    expect(store.confirmPhone(agora), '11911112222', reason: 'pediu para ir a quem paga');
  });

  test('Avisa quando o WhatsApp do cliente é o mesmo de quem paga', () {
    final store = BillingStore.instance;
    store.savePlan(const StudentPlan(id: 'pai', name: 'Luiz', rate: 100, phone: '(11) 95555-6666'));
    store.savePlan(const StudentPlan(id: 'avo', name: 'Dona Maria', rate: 100, phone: '11955556666', payerId: 'pai'));
    final avo = store.activePlans.firstWhere((p) => p.id == 'avo');
    final pai = store.activePlans.firstWhere((p) => p.id == 'pai');
    expect(store.phoneSameAsPayer(avo), isTrue);
    expect(store.phoneSameAsPayer(pai), isFalse, reason: 'quem paga não é avisado sobre si mesmo');
  });

  testWidgets('Minhas missões mostra a agenda de hoje', (tester) async {
    final store = BillingStore.instance;
    await tester.binding.setSurfaceSize(const Size(390, 2400));
    await tester.pumpWidget(MaterialApp(
      theme: CF.theme(),
      home: const Scaffold(body: SingleChildScrollView(child: SalaScreen())),
    ));
    await tester.pump();
    final today = store.sessionsOn(store.today).where((e) => store.happens(e.$2.outcome)).toList();
    if (today.isEmpty) {
      expect(find.text('Sua agenda de hoje'), findsNothing);
    } else {
      expect(find.text('Sua agenda de hoje'), findsOneWidget);
      expect(find.text(today.first.$1.name), findsWidgets);
    }
    expect(tester.takeException(), isNull);
  });
}
