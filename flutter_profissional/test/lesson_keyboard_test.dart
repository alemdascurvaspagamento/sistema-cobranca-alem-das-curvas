import 'package:coachflow_profissional/billing/billing_engine.dart';
import 'package:coachflow_profissional/billing/billing_screen.dart';
import 'package:coachflow_profissional/billing/billing_store.dart';
import 'package:coachflow_profissional/profile/profession_profile.dart';
import 'package:coachflow_profissional/ui/cf_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Com o teclado aberto na observação da aula, o botão Salvar continua tocável.
void main() {
  setUp(() {
    CF.useGoogleFonts = false;
    BillingStore.instance.seed(professionById('personal'), BillingModel.perSession);
  });

  testWidgets('Teclado não cobre o Salvar da aula', (tester) async {
    final store = BillingStore.instance;
    // Primeiro atendimento dos próximos dias.
    (StudentPlan, LessonLine)? first;
    for (var i = 0; i < 14 && first == null; i++) {
      final day = store.today.add(Duration(days: i));
      final list = store.sessionsOn(day);
      if (list.isNotEmpty) first = list.first;
    }
    expect(first, isNotNull);

    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: CF.theme(),
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox.expand();
      })),
    ));
    openLessonEditor(ctx, first!.$1, first.$2);
    await tester.pumpAndSettle();

    // Toca na observação e abre o "teclado" (336 pontos, como num iPhone).
    await tester.tap(find.widgetWithText(TextField, 'Observação (opcional)'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Observação (opcional)'), 'Treino de pernas, carga 20 kg');
    await tester.pumpAndSettle();

    final save = find.textContaining('Salvar ');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsOneWidget, reason: 'o botão Salvar precisa ficar acima do teclado');
    final box = tester.getRect(save);
    expect(box.bottom <= 844 - 336, isTrue, reason: 'Salvar termina em ${box.bottom}, teclado começa em ${844 - 336}');
    expect(tester.takeException(), isNull);
  });
}
