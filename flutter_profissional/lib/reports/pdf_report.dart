import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../billing/billing_engine.dart';
import '../billing/billing_store.dart';
import '../profile/profession_profile.dart';

/// Números do mês usados no relatório em PDF.
class ReportData {
  ReportData._();

  late DateTime month;
  late MonthForecast f;
  late SessionStats st;
  int clients = 0;
  int scheduled = 0; // atendimentos previstos no mês (todos os que acontecem)
  int done = 0; // apontados como realizados
  int pending = 0; // já passaram e ainda não foram apontados
  int upcoming = 0; // ainda vão acontecer
  final trend = <(DateTime, double income, double expenses, int sessions)>[];
  final rows = <(String name, int lessons, double total, double got, double open, String status)>[];
  final expenses = <(String desc, double amount, bool paid)>[];

  /// Reúne tudo do mês [month] e dos 5 meses anteriores.
  factory ReportData.from(BillingStore store, DateTime month) {
    final d = ReportData._();
    final m = DateTime(month.year, month.month);
    final today = dateOnly(store.today);
    d.month = m;
    d.f = store.forecast(m);
    d.st = store.sessionStats(m);
    d.clients = store.activePlans.length;
    for (final list in store.sessionsInMonth(m).values) {
      for (final (_, line) in list) {
        if (!store.happens(line.outcome)) continue;
        d.scheduled++;
        if (line.record?.status == LessonStatus.completed) {
          d.done++;
        } else if (dateOnly(line.date).isBefore(today)) {
          d.pending++;
        } else {
          d.upcoming++;
        }
      }
    }
    for (var i = 5; i >= 0; i--) {
      final mm = DateTime(m.year, m.month - i);
      final ff = store.forecast(mm);
      var n = 0;
      for (final list in store.sessionsInMonth(mm).values) {
        n += list.where((e) => store.happens(e.$2.outcome)).length;
      }
      d.trend.add((mm, ff.incomeNow, ff.expensesPlanned, n));
    }
    for (final p in store.activePlans) {
      final b = store.bill(p, month: m);
      d.rows.add((p.name, b.billedLessons, b.total, store.received(p.id, month: m), store.remaining(p, month: m),
          store.status(p, month: m).label));
    }
    d.rows.sort((a, b) => b.$3.compareTo(a.$3));
    for (final e in store.expensesFor(m)) {
      d.expenses.add((e.description, e.amount, store.paidAt(e) != null));
    }
    return d;
  }
}

const _teal = PdfColor.fromInt(0xFF0A7E8C);
const _ink = PdfColor.fromInt(0xFF0F2236);
const _muted = PdfColor.fromInt(0xFF55657A);
const _line = PdfColor.fromInt(0xFFDDE4EE);
const _soft = PdfColor.fromInt(0xFFF2F5F9);
const _sun = PdfColor.fromInt(0xFFF5B82E);
const _red = PdfColor.fromInt(0xFFB42330);
const _green = PdfColor.fromInt(0xFF0E7C55);
const _violet = PdfColor.fromInt(0xFF5B3FB0);

String _two(int n) => n.toString().padLeft(2, '0');
String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _m(num v) => money(v).replaceAll('−', '-');

/// Monta o relatório do mês em PDF (A4), com a marca do Léguno e o nome do profissional.
Future<Uint8List> buildReportPdf(BillingStore store, {required DateTime month, required String proName}) async {
  final d = ReportData.from(store, month);
  final t = store.terms;
  Future<pw.Font?> font(String f) async {
    try {
      return pw.Font.ttf(await rootBundle.load('assets/fonts/$f'));
    } catch (_) {
      return null;
    }
  }

  final regular = await font('Barlow-Regular.ttf');
  final semi = await font('Barlow-SemiBold.ttf');
  final bold = await font('Barlow-Bold.ttf');
  pw.MemoryImage? logo;
  try {
    logo = pw.MemoryImage((await rootBundle.load('assets/icon/icon.png')).buffer.asUint8List());
  } catch (_) {}

  final theme = regular == null
      ? pw.ThemeData.base()
      : pw.ThemeData.withFont(base: regular, bold: bold ?? regular, italic: regular, boldItalic: bold ?? regular);
  // Sem a fonte, o PDF usa a Helvetica, que não tem alguns símbolos: troca por equivalentes.
  String s(String v) => regular != null ? v : v.replaceAll(RegExp(r'[^\x00-\xFF]'), '-');

  pw.TextStyle st(double size, {PdfColor color = _ink, bool strong = false, bool mid = false}) => pw.TextStyle(
        fontSize: size,
        color: color,
        font: strong ? bold : (mid ? semi : regular),
        fontWeight: strong || mid ? pw.FontWeight.bold : pw.FontWeight.normal,
      );

  final monthName = '${_cap(monthNames[d.month.month - 1])} de ${d.month.year}';
  final now = DateTime.now();
  final made = '${_two(now.day)}/${_two(now.month)}/${now.year} às ${_two(now.hour)}:${_two(now.minute)}';

  pw.Widget section(String title, String subtitle) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 8),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(s(title), style: st(14, strong: true)),
          pw.Text(s(subtitle), style: st(9, color: _muted)),
        ]),
      );

  pw.Widget kpi(String label, String value, PdfColor accent, [String? note]) => pw.Expanded(
        child: pw.Container(
          margin: const pw.EdgeInsets.symmetric(horizontal: 3),
          padding: const pw.EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: pw.BoxDecoration(
            color: _soft,
            borderRadius: pw.BorderRadius.circular(6),
            border: pw.Border(left: pw.BorderSide(color: accent, width: 3)),
          ),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(s(label.toUpperCase()), style: st(7, color: _muted, mid: true)),
            pw.SizedBox(height: 3),
            pw.Text(s(value), style: st(15, strong: true)),
            if (note != null) pw.Text(s(note), style: st(7.5, color: _muted)),
          ]),
        ),
      );

  // Gráfico de colunas: ganhos x gastos dos últimos 6 meses.
  pw.Widget moneyChart() {
    const h = 110.0;
    final maxV = d.trend.fold<double>(1, (a, e) => [a, e.$2, e.$3].reduce((x, y) => x > y ? x : y));
    pw.Widget bar(double v, PdfColor c) => pw.Container(width: 16, height: (v / maxV * h).clamp(0, h), color: c);
    return pw.Column(children: [
      pw.SizedBox(
        height: h + 28,
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, mainAxisAlignment: pw.MainAxisAlignment.spaceAround, children: [
          for (final e in d.trend)
            pw.Column(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
              pw.Text(s(moneyCompact(e.$2).replaceAll('R\$ ', '')), style: st(6.5, color: _teal, mid: true)),
              pw.SizedBox(height: 2),
              pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [bar(e.$2, _teal), pw.SizedBox(width: 3), bar(e.$3, _sun)]),
              pw.SizedBox(height: 4),
              pw.Text(s('${monthNames[e.$1.month - 1].substring(0, 3)}/${e.$1.year % 100}'),
                  style: st(8, color: e.$1 == d.month ? _ink : _muted, strong: e.$1 == d.month)),
            ]),
        ]),
      ),
      pw.SizedBox(height: 6),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
        pw.Container(width: 8, height: 8, color: _teal),
        pw.Text(s('  Recebido   '), style: st(8, color: _muted)),
        pw.Container(width: 8, height: 8, color: _sun),
        pw.Text(s('  Despesas'), style: st(8, color: _muted)),
      ]),
    ]);
  }

  // Barras horizontais: atendimentos do mês por situação.
  pw.Widget sessionsChart() {
    final items = [
      ('Apontad${t.g('a', 'o')}s como realizad${t.g('a', 'o')}s', d.done, _green),
      ('Já passaram, sem apontamento', d.pending, _sun),
      ('Ainda vão acontecer', d.upcoming, _teal),
      ('Remarcad${t.g('a', 'o')}s para outra data', d.st.moved, _violet),
      ('Reposições', d.st.makeUps, _teal),
      ('Faltas e cancelamentos', d.st.cancelled, _red),
      ('Feriados', d.st.holidays, _muted),
    ];
    final maxV = items.fold<int>(1, (a, e) => e.$2 > a ? e.$2 : a);
    return pw.Column(children: [
      for (final (label, n, c) in items)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
          child: pw.Row(children: [
            pw.SizedBox(width: 150, child: pw.Text(s(label), style: st(8.5, color: _ink))),
            pw.Expanded(
              child: pw.Row(children: [
                pw.Container(width: n == 0 ? 1.5 : 210 * n / maxV, height: 11, color: c),
                pw.SizedBox(width: 5),
                pw.Text('$n', style: st(9, strong: true)),
              ]),
            ),
          ]),
        ),
    ]);
  }

  // Linha (colunas finas) de atendimentos por mês.
  pw.Widget sessionsTrend() {
    const h = 70.0;
    final maxV = d.trend.fold<int>(1, (a, e) => e.$4 > a ? e.$4 : a);
    return pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, mainAxisAlignment: pw.MainAxisAlignment.spaceAround, children: [
      for (final e in d.trend)
        pw.Column(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
          pw.Text('${e.$4}', style: st(8, strong: true, color: e.$1 == d.month ? _ink : _muted)),
          pw.SizedBox(height: 2),
          pw.Container(width: 26, height: (h * e.$4 / maxV).clamp(1, h), color: e.$1 == d.month ? _ink : _line),
          pw.SizedBox(height: 4),
          pw.Text(s('${monthNames[e.$1.month - 1].substring(0, 3)}/${e.$1.year % 100}'), style: st(8, color: _muted)),
        ]),
    ]);
  }

  pw.Widget table(List<String> head, List<List<String>> rows, {List<int> right = const []}) {
    pw.Widget cell(String v, int i, {bool header = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: pw.Text(s(v),
              textAlign: right.contains(i) ? pw.TextAlign.right : pw.TextAlign.left,
              style: header ? st(7.5, color: PdfColors.white, mid: true) : st(8.5)),
        );
    return pw.Table(
      border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.6)),
      children: [
        pw.TableRow(decoration: const pw.BoxDecoration(color: _ink), children: [for (var i = 0; i < head.length; i++) cell(head[i], i, header: true)]),
        for (var r = 0; r < rows.length; r++)
          pw.TableRow(
            decoration: pw.BoxDecoration(color: r.isOdd ? _soft : PdfColors.white),
            children: [for (var i = 0; i < rows[r].length; i++) cell(rows[r][i], i)],
          ),
      ],
    );
  }

  final doc = pw.Document(title: 'Relatório Léguno - $monthName', author: proName, creator: 'Léguno');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    theme: theme,
    margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
    header: (ctx) => pw.Container(
      padding: const pw.EdgeInsets.all(12),
      margin: const pw.EdgeInsets.only(bottom: 6),
      decoration: pw.BoxDecoration(color: _ink, borderRadius: pw.BorderRadius.circular(8)),
      child: pw.Row(children: [
        if (logo != null) pw.ClipRRect(horizontalRadius: 6, verticalRadius: 6, child: pw.Image(logo, width: 34, height: 34)),
        pw.SizedBox(width: 10),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(s('Léguno'), style: st(16, strong: true, color: PdfColors.white)),
            pw.Text(s('Relatório do mês · $monthName'), style: st(9, color: const PdfColor.fromInt(0xFFC9D6E2))),
          ]),
        ),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text(s(proName), style: st(11, strong: true, color: PdfColors.white)),
          pw.Text(s(ProfessionalProfile.instance.profession.name), style: st(8.5, color: _sun)),
        ]),
      ]),
    ),
    footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(s('Gerado pelo Léguno em $made · app.leguno.com.br'), style: st(7.5, color: _muted)),
      pw.Text('${ctx.pageNumber}/${ctx.pagesCount}', style: st(7.5, color: _muted)),
    ]),
    build: (ctx) => [
      section('Resumo financeiro', 'Valores do mês de $monthName'),
      pw.Row(children: [
        kpi('Recebido', _m(d.f.incomeNow), _green, 'de ${_m(d.f.incomePlanned)} previstos'),
        kpi('A receber', _m(d.f.open), _sun, '${d.f.openRate}% das cobranças'),
        kpi('Despesas', _m(d.f.expensesPlanned), _red, 'pagas ${_m(d.f.expensesPaid)}'),
        kpi('Sobrou até agora', _m(d.f.resultNow), _teal, 'previsto ${_m(d.f.resultPlanned)}'),
      ]),
      pw.SizedBox(height: 6),
      pw.Row(children: [
        kpi('${t.clientsTitle} ativos', '${d.clients}', _ink),
        kpi('${t.sessionsTitle} no mês', '${d.scheduled}', _teal),
        kpi('Remarcações', '${d.st.moved}', _violet, 'reposições: ${d.st.makeUps}'),
        kpi('Faltas e cancelamentos', '${d.st.cancelled}', _red, 'cobrad${t.g('a', 'o')}s: ${d.st.cancelledCharged}'),
      ]),
      section('Ganhos e gastos', 'Recebido e despesas nos últimos 6 meses'),
      moneyChart(),
      section('${t.sessionsTitle} do mês', 'Situação de cada ${t.session} em $monthName'),
      sessionsChart(),
      section('${t.sessionsTitle} por mês', 'Quantos aconteceram (ou estão previstos) em cada mês'),
      sessionsTrend(),
      section('Por ${t.client}', 'Valor do mês, recebido e o que falta receber'),
      table(
        [t.clientTitle, t.sessionsTitle, 'Valor do mês', 'Recebido', 'Falta', 'Situação'],
        [
          for (final r in d.rows) [r.$1, '${r.$2}', _m(r.$3), _m(r.$4), _m(r.$5), r.$6],
          if (d.rows.isEmpty) ['Nenhum cliente ativo', '', '', '', '', ''],
        ],
        right: const [1, 2, 3, 4],
      ),
      section('Despesas do mês', d.expenses.isEmpty ? 'Nenhuma despesa cadastrada' : 'Fixas e extras cadastradas no Léguno'),
      if (d.expenses.isNotEmpty)
        table(
          ['Descrição', 'Valor', 'Situação'],
          [for (final e in d.expenses) [e.$1, _m(e.$2), e.$3 ? 'Paga' : 'A pagar']],
          right: const [1],
        ),
    ],
  ));
  return doc.save();
}

/// Gera e baixa (computador) ou salva (celular) o relatório do mês.
Future<String> downloadReportPdf(BillingStore store, {required DateTime month, required String proName}) async {
  final bytes = await buildReportPdf(store, month: month, proName: proName);
  final name = 'leguno-relatorio-${month.year}-${_two(month.month)}';
  return FileSaver.instance.saveFile(name: name, bytes: bytes, ext: 'pdf', mimeType: MimeType.pdf);
}
