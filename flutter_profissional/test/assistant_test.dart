import 'package:coachflow_profissional/billing/billing_engine.dart';
import 'package:coachflow_profissional/billing/billing_store.dart';
import 'package:coachflow_profissional/profile/profession_profile.dart';
import 'package:coachflow_profissional/secretary/assistant.dart';
import 'package:coachflow_profissional/secretary/missions.dart';
import 'package:coachflow_profissional/secretary/sala_screen.dart';
import 'package:coachflow_profissional/ui/cf_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Léa e Léo: escolha do assistente, troca e mensagens com dados reais.
void main() {
  setUp(() {
    CF.useGoogleFonts = false;
    AssistantPrefs.instance.clear();
  });

  for (final size in const [Size(390, 900), Size(1400, 1000)]) {
    testWidgets('Escolher o Léo mostra as boas-vindas dele (${size.width.toInt()} px)', (tester) async {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(MaterialApp(
        theme: CF.theme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(child: TextButton(onPressed: () => openAssistantChoice(context), child: const Text('abrir'))),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Quem será seu assistente virtual?'), findsOneWidget);
      expect(find.text('Escolher Léa'), findsOneWidget);
      expect(find.text('Escolher mais tarde'), findsOneWidget);
      await tester.ensureVisible(find.text('Escolher Léo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Escolher Léo'));
      await tester.pumpAndSettle();
      expect(AssistantPrefs.instance.who, AssistantWho.leo);
      expect(find.textContaining('Eu sou o Léo'), findsOneWidget);
      await tester.tap(find.text('Vamos!'));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('A mensagem do assistente usa as missões reais do dia', (tester) async {
    BillingStore.instance.seed(professionById('personal'), BillingModel.perSession);
    late (AssistantPose, String) mood;
    late List<Mission> missions;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      missions = todaysMissions(context);
      mood = assistantMood(missions);
      return const SizedBox();
    })));
    if (missions.isEmpty) {
      expect(mood.$1, isNot(AssistantPose.missoes));
    } else {
      expect(mood.$1, AssistantPose.missoes);
    }
    expect(mood.$2, isNotEmpty);
  });

  for (final who in AssistantWho.values) {
    testWidgets('Minhas missões só fala d${who.article} ${who.name} depois da troca', (tester) async {
      BillingStore.instance.seed(professionById('personal'), BillingModel.perSession);
      final other = who == AssistantWho.lea ? AssistantWho.leo : AssistantWho.lea;
      AssistantPrefs.instance.choose(other);
      AssistantPrefs.instance.choose(who);
      await tester.binding.setSurfaceSize(const Size(390, 1600));
      await tester.pumpWidget(MaterialApp(
        theme: CF.theme(),
        home: const Scaffold(body: SingleChildScrollView(child: SalaScreen())),
      ));
      await tester.pump();
      expect(find.textContaining(who.name), findsWidgets);
      expect(find.textContaining(other.name), findsNothing);
    });
  }

  test('A conta de atendimentos de hoje diminui ao longo do dia', () {
    BillingStore.instance.seed(professionById('personal'), BillingModel.perSession);
    final today = BillingStore.instance.today;
    final morning = todaySessions(DateTime(today.year, today.month, today.day, 0, 1));
    final night = todaySessions(DateTime(today.year, today.month, today.day, 23, 59));
    expect(morning.left, morning.total, reason: 'de madrugada, nada terminou');
    expect(night.left <= morning.left, isTrue);
    if (morning.total > 0) {
      final (_, words) = assistantMood(const [], now: DateTime(today.year, today.month, today.day, 23, 59));
      expect(words, anyOf(contains('concluídos'), contains('já terminaram'), contains('Faltam')));
      final (_, early) = assistantMood(const [], now: DateTime(today.year, today.month, today.day, 0, 1));
      expect(early, contains('Você tem'));
    }
  });

  testWidgets('"Escolher mais tarde" é legível no fundo escuro', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    await tester.pumpWidget(MaterialApp(
      theme: CF.theme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(child: TextButton(onPressed: () => openAssistantChoice(context), child: const Text('abrir'))),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    final button = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Escolher mais tarde'));
    expect(button.style!.foregroundColor!.resolve(<WidgetState>{}), Colors.white);
  });
}
