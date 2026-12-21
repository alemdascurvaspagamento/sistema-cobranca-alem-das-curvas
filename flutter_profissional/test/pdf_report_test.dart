import 'package:coachflow_profissional/billing/billing_engine.dart';
import 'package:coachflow_profissional/billing/billing_store.dart';
import 'package:coachflow_profissional/profile/profession_profile.dart';
import 'package:coachflow_profissional/reports/pdf_report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Relatório do mês em PDF sai com números e páginas', () async {
    final store = BillingStore.instance..seed(professionById('personal'), BillingModel.perSession);
    final m = DateTime(store.today.year, store.today.month);
    final data = ReportData.from(store, m);
    expect(data.trend.length, 6);
    expect(data.scheduled, greaterThan(0));
    expect(data.done + data.pending + data.upcoming, data.scheduled);
    final bytes = await buildReportPdf(store, month: m, proName: 'Profissional de Teste');
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(20000));
  });
}
