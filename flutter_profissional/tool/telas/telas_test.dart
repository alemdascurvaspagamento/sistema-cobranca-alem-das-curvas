// Gera fotos das telas do Léguno (dados de demonstração) para apresentações.
// Não faz parte dos testes normais: roda só pelo workflow "Telas para apresentação".
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coachflow_profissional/billing/billing_engine.dart';
import 'package:coachflow_profissional/billing/billing_screen.dart';
import 'package:coachflow_profissional/billing/billing_store.dart';
import 'package:coachflow_profissional/booking_requests.dart';
import 'package:coachflow_profissional/profile/profession_profile.dart';
import 'package:coachflow_profissional/screens/agenda_screen.dart';
import 'package:coachflow_profissional/screens/clients_screen.dart';
import 'package:coachflow_profissional/screens/finance_screen.dart';
import 'package:coachflow_profissional/secretary/assistant.dart';
import 'package:coachflow_profissional/secretary/sala_screen.dart';
import 'package:coachflow_profissional/ui/cf_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _size = Size(390, 844);
final _out = Directory(Platform.environment['TELAS_OUT'] ?? 'telas_saida');

Future<void> _loadFonts() async {
  final dir = Platform.environment['FONTS_DIR'] ?? 'fonts';
  final files = Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.ttf')).toList();
  // Nos testes, textos sem fonte conhecida saem como quadradinhos (fonte "FlutterTest"/"Ahem").
  // Carrega a Barlow com esses nomes também, para a foto sair com letras de verdade.
  for (final family in ['Roboto', 'FlutterTest', 'Ahem', 'Barlow']) {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
    }
    await l.load();
  }
  final icons = Platform.environment['ICONS_FONT'];
  if (icons != null && File(icons).existsSync()) {
    final l = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(File(icons).readAsBytesSync().buffer)));
    await l.load();
  }
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 3);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    _out.createSync(recursive: true);
    File('${_out.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<GlobalKey> _open(WidgetTester tester, Widget home) async {
  final key = GlobalKey();
  tester.view.physicalSize = _size * 3;
  tester.view.devicePixelRatio = 3;
  await tester.pumpWidget(RepaintBoundary(
    key: key,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _theme(),
      builder: (c, child) => DefaultTextStyle.merge(style: const TextStyle(fontFamily: 'Barlow'), child: child!),
      home: home,
    ),
  ));
  // Imagens da Léa/Léo precisam carregar de verdade.
  await tester.runAsync(() async {
    for (final e in tester.elementList(find.byType(Image))) {
      final img = e.widget as Image;
      await precacheImage(img.image, e);
    }
  });
  await tester.pumpAndSettle();
  return key;
}

ThemeData _theme() {
  final t = CF.theme();
  ButtonStyle? f(ButtonStyle? s) => s?.copyWith(
        textStyle: WidgetStateProperty.resolveWith((st) =>
            (s.textStyle?.resolve(st) ?? const TextStyle()).copyWith(fontFamily: 'Barlow')),
      );
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamily: 'Barlow'),
    primaryTextTheme: t.primaryTextTheme.apply(fontFamily: 'Barlow'),
    filledButtonTheme: FilledButtonThemeData(style: f(t.filledButtonTheme.style)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: f(t.elevatedButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: f(t.outlinedButtonTheme.style)),
    textButtonTheme: TextButtonThemeData(style: f(t.textButtonTheme.style)),
    chipTheme: t.chipTheme.copyWith(labelStyle: (t.chipTheme.labelStyle ?? const TextStyle()).copyWith(fontFamily: 'Barlow')),
    inputDecorationTheme: t.inputDecorationTheme.copyWith(
      labelStyle: (t.inputDecorationTheme.labelStyle ?? const TextStyle()).copyWith(fontFamily: 'Barlow'),
      hintStyle: (t.inputDecorationTheme.hintStyle ?? const TextStyle()).copyWith(fontFamily: 'Barlow'),
    ),
  );
}

BuildContext _ctx(WidgetTester tester) => tester.element(find.byType(Scaffold).first);

void main() {
  setUpAll(() async {
    CF.useGoogleFonts = false;
    await _loadFonts();
  });
  setUp(() {
    AssistantPrefs.instance.clear();
    BillingStore.instance.seed(professionById('personal'), BillingModel.perSession);
  });
  tearDown(() {});

  Widget page(Widget child) => Scaffold(backgroundColor: CF.bg, body: SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child)));

  testWidgets('01 Minhas missões (Léa)', (t) async {
    final k = await _open(t, page(const SalaScreen()));
    final rp = t.renderObject<RenderParagraph>(find.byType(RichText).first);
    // ignore: avoid_print
    print('FONTE-USADA: ${rp.text.style?.fontFamily} / ${rp.text.style?.fontFamilyFallback}');
    await _shot(t, k, '01_missoes_lea');
  });

  testWidgets('02 Agenda mês e dia', (t) async {
    final k = await _open(t, page(const AgendaScreen()));
    if (find.text('Mês').evaluate().isNotEmpty) {
      await t.tap(find.text('Mês').first);
      await t.pumpAndSettle();
    }
    await _shot(t, k, '02_agenda_mes');
    if (find.text('Semana').evaluate().isNotEmpty) {
      await t.tap(find.text('Semana').first);
      await t.pumpAndSettle();
      await _shot(t, k, '03_agenda_semana');
    }
    if (find.text('Dia').evaluate().isNotEmpty) {
      await t.tap(find.text('Dia').first);
      await t.pumpAndSettle();
      await _shot(t, k, '04_agenda_dia');
    }
  });

  testWidgets('05 Aula: remarcar', (t) async {
    final store = BillingStore.instance;
    (StudentPlan, LessonLine)? first;
    for (var i = 0; i < 14 && first == null; i++) {
      final list = store.sessionsOn(store.today.add(Duration(days: i)));
      if (list.isNotEmpty) first = list.first;
    }
    final k = await _open(t, Scaffold(backgroundColor: CF.bg, body: const SizedBox.expand()));
    openLessonEditor(_ctx(t), first!.$1, first.$2);
    await t.pumpAndSettle();
    await _shot(t, k, '05_aula_status');
    final moved = find.text(LessonStatus.moved.label(store.terms));
    if (moved.evaluate().isNotEmpty) {
      await t.tap(moved.first);
      await t.pumpAndSettle();
      await _shot(t, k, '06_aula_remarcar');
    }
  });

  testWidgets('07 Link de agendamento', (t) async {
    final k = await _open(t, const BookingPublicDemo());
    await _shot(t, k, '07_link_agendamento');
  });

  testWidgets('08 Cobranças', (t) async {
    final k = await _open(t, page(const BillingScreen()));
    await _shot(t, k, '08_cobrancas');
    final plan = BillingStore.instance.activePlans.first;
    openBillDetail(_ctx(t), plan);
    await t.pumpAndSettle();
    await _shot(t, k, '09_conta_do_aluno');
  });

  testWidgets('10 Pagamento', (t) async {
    final k = await _open(t, Scaffold(backgroundColor: CF.bg, body: const SizedBox.expand()));
    openPaymentSheet(_ctx(t), BillingStore.instance.activePlans.first);
    await t.pumpAndSettle();
    await _shot(t, k, '10_registrar_pagamento');
  });

  testWidgets('11 Alunos', (t) async {
    final k = await _open(t, page(const ClientsScreen()));
    await _shot(t, k, '11_alunos');
  });

  testWidgets('12 Financeiro', (t) async {
    final k = await _open(t, page(FinanceScreen(onBilling: () {}, onReports: () {})));
    await _shot(t, k, '12_financeiro');
  });
}
