import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../pay_link.dart';
import '../ui/cf_theme.dart';
import '../ui/motion.dart';
import '../ui/widgets.dart';
import 'billing_engine.dart';
import 'billing_store.dart';
import '../data/usage.dart';
import '../ui/whatsapp.dart';

/// Vocabulário da profissão escolhida (aula, sessão, consulta...).
Terms get _t => BillingStore.instance.terms;

enum _Filter { all, open, overdue, paid }

/// Tela de Cobranças: placar do mês e a conta de cada cliente.
class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key, this.onOpenRules});
  final VoidCallback? onOpenRules;

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  final store = BillingStore.instance;
  _Filter filter = _Filter.all;
  bool table = true;
  int page = 0;
  static const perPage = 15;
  final listKey = GlobalKey();

  void _goTo(int p) {
    setState(() => page = p);
    WidgetsBinding.instance.addPostFrameCallback((_) => scrollToKey(listKey));
  }

  bool _matches(StudentPlan p) {
    final s = store.status(p);
    return switch (filter) {
      _Filter.all => true,
      _Filter.open => s == BillStatus.pending || s == BillStatus.partial,
      _Filter.overdue => s == BillStatus.overdue,
      _Filter.paid => s == BillStatus.paid,
    };
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final plans = store.activePlans;
        final shown = plans.where(_matches).toList()
          ..sort((a, b) => _order(store.status(a)).compareTo(_order(store.status(b))));
        final pages = (shown.length / perPage).ceil();
        final current = pages == 0 ? 0 : page.clamp(0, pages - 1);
        final pageList = shown.skip(current * perPage).take(perPage).toList();
        final counts = {
          _Filter.all: plans.length,
          _Filter.open: store.countStatus(BillStatus.pending) + store.countStatus(BillStatus.partial),
          _Filter.overdue: store.countStatus(BillStatus.overdue),
          _Filter.paid: store.countStatus(BillStatus.paid),
        };
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Header(store: store),
          const SizedBox(height: 14),
          _Scoreboard(store: store),
          const SizedBox(height: 12),
          KpiRow([
            KpiCard(icon: Icons.groups_rounded, label: 'Todos', value: '${counts[_Filter.all]}', color: CF.blue, accent: true,
                selected: filter == _Filter.all, onTap: () => setState(() { filter = _Filter.all; page = 0; })),
            KpiCard(icon: Icons.hourglass_bottom_rounded, label: 'A receber', value: '${counts[_Filter.open]}', color: CF.amber, accent: true,
                selected: filter == _Filter.open, onTap: () => setState(() { filter = _Filter.open; page = 0; })),
            KpiCard(icon: Icons.error_rounded, label: 'Atrasados', value: '${counts[_Filter.overdue]}', color: CF.red, accent: true,
                selected: filter == _Filter.overdue, onTap: () => setState(() { filter = _Filter.overdue; page = 0; })),
            KpiCard(icon: Icons.check_circle_rounded, label: 'Pagos', value: '${counts[_Filter.paid]}', color: CF.green, accent: true,
                selected: filter == _Filter.paid, onTap: () => setState(() { filter = _Filter.paid; page = 0; })),
          ]),
          const SizedBox(height: 14),
          PillGrid(columns: 4, narrowColumns: 2, children: [
            for (final f in _Filter.values)
              Pill(
                label: _filterLabel(f),
                count: '${counts[f]}',
                selected: filter == f,
                onTap: () => setState(() { filter = f; page = 0; }),
              ),
          ]),
          Builder(builder: (context) {
            final queue = _chargeQueue();
            if (queue.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: CF.whatsapp, minimumSize: const Size(0, 44)),
                  onPressed: () => showChargeQueue(context),
                  icon: const Icon(Icons.forward_to_inbox_rounded, size: 20),
                  label: Text('Cobrar todos (${queue.length})'),
                ),
              ),
            );
          }),
          SizedBox(key: listKey, height: 12),
          if (shown.isEmpty)
            _EmptyState(filter: filter, onShowAll: () => setState(() => filter = _Filter.all))
          else
            LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 980;
              if (wide && table) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: LayoutToggle(table: table, onChanged: (v) => setState(() => table = v)),
                  ),
                  const SizedBox(height: 10),
                  _BillingTable(plans: pageList),
                ]);
              }
              final columns = wide ? 2 : 1;
              const gap = 12.0;
              final w = (box.maxWidth - gap * (columns - 1)) / columns;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (wide) ...[
                  Align(
                    alignment: Alignment.centerRight,
                    child: LayoutToggle(table: table, onChanged: (v) => setState(() => table = v)),
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(spacing: gap, runSpacing: gap, children: [
                  for (final p in pageList) SizedBox(width: w, child: StudentBillCard(plan: p)),
                ]),
              ]);
            }),
          Pager(page: current, pages: pages, onChanged: _goTo, total: shown.length, perPage: perPage),
          const SizedBox(height: 16),
          _RulesHint(store: store, onOpenRules: widget.onOpenRules),
          const SizedBox(height: 8),
        ]);
      },
    );
  }

  static int _order(BillStatus s) => switch (s) {
        BillStatus.overdue => 0,
        BillStatus.partial => 1,
        BillStatus.pending => 2,
        BillStatus.paid => 3,
        BillStatus.nothing => 4,
      };

  static String _filterLabel(_Filter f) => switch (f) {
        _Filter.all => 'Todos',
        _Filter.open => 'A receber',
        _Filter.overdue => 'Atrasados',
        _Filter.paid => 'Pagos',
      };
}

class _Header extends StatelessWidget {
  const _Header({required this.store});
  final BillingStore store;

  @override
  Widget build(BuildContext context) {
    final m = store.selectedMonth;
    final isCurrent = m.year == store.today.year && m.month == store.today.month;
    final title = Row(children: [
      const IconBadge(Icons.receipt_long_rounded, color: CF.green, size: 46),
      const SizedBox(width: 12),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('Cobranças', maxLines: 1, softWrap: false, style: CF.body(28, weight: FontWeight.w700)),
        ),
      ),
    ]);
    final month = Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: 'Mês anterior',
        onPressed: () => store.shiftMonth(-1),
        icon: const Icon(Icons.chevron_left_rounded),
      ),
      InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: isCurrent
            ? null
            : () => store.goToMonth(DateTime(store.today.year, store.today.month)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(children: [
            Text('${capitalize(monthNames[m.month - 1])} ${m.year}',
                style: CF.body(16, weight: FontWeight.w700)),
            if (!isCurrent) Text('voltar para hoje', style: CF.body(12, color: CF.blue)),
          ]),
        ),
      ),
      IconButton(
        tooltip: 'Próximo mês',
        onPressed: () => store.shiftMonth(1),
        icon: const Icon(Icons.chevron_right_rounded),
      ),
    ]);
    // No celular (e com letra maior, comum no Android) o mês desce para a linha de baixo.
    return LayoutBuilder(builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      if (box.maxWidth < 520 * scale) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          title,
          const SizedBox(height: 6),
          Center(child: month),
        ]);
      }
      return Row(children: [Expanded(child: title), month]);
    });
  }
}

class _Scoreboard extends StatelessWidget {
  const _Scoreboard({required this.store});
  final BillingStore store;

  @override
  Widget build(BuildContext context) {
    final total = store.monthTotal;
    final received = store.monthReceived;
    final remaining = store.monthRemaining;
    final progress = total <= 0 ? 0.0 : received / total;
    final overdue = store.countStatus(BillStatus.overdue);
    final month = monthNames[store.selectedMonth.month - 1];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(color: CF.ink, borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconBadge(Icons.check_circle_rounded, color: CF.mint, size: 24),
                const SizedBox(width: 8),
                Text('RECEBIDO', style: CF.body(12.5, color: Colors.white70, weight: FontWeight.w700)),
              ]),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: CountUpText(moneyCompact(received), style: CF.score(40, color: Colors.white)),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Flexible(child: Text('FALTA RECEBER', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: CF.body(12.5, color: Colors.white70, weight: FontWeight.w700))),
                const SizedBox(width: 8),
                IconBadge(Icons.hourglass_bottom_rounded, color: CF.lap, size: 24),
              ]),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: CountUpText(moneyCompact(remaining), style: CF.score(40, color: CF.lap)),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        LaneTrack(progress: progress),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: Text(
              total <= 0
                  ? 'Nenhuma cobrança em $month.'
                  : '${(progress * 100).round()}% de ${money(total)} previstos em $month',
              style: CF.body(14, color: Colors.white70),
            ),
          ),
          if (overdue > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: CF.red.withValues(alpha: .22),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(overdue == 1 ? '1 atrasado' : '$overdue atrasados',
                  style: CF.body(13, color: const Color(0xFFFFB4B9), weight: FontWeight.w700)),
            ),
        ]),
      ]),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filter, required this.onShowAll});
  final _Filter filter;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: CF.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: CF.line),
        ),
        child: Column(children: [
          Icon(filter == _Filter.overdue ? Icons.celebration_rounded : Icons.inbox_rounded,
              size: 36, color: CF.muted),
          const SizedBox(height: 10),
          Text(
            filter == _Filter.overdue ? 'Ninguém atrasado neste mês.' : 'Nenhum ${_t.client} nesta lista.',
            textAlign: TextAlign.center,
            style: CF.body(17, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          TextButton(onPressed: onShowAll, child: Text('Ver todos os ${_t.clients}')),
        ]),
      );
}

class _RulesHint extends StatelessWidget {
  const _RulesHint({required this.store, this.onOpenRules});
  final BillingStore store;
  final VoidCallback? onOpenRules;

  @override
  Widget build(BuildContext context) {
    final r = store.rules;
    final parts = [
      switch (r.cancel) {
        CancelRule.compensate => 'falta é cobrada e descontada no mês seguinte',
        CancelRule.charge => 'falta é cobrada',
        CancelRule.waive => 'cancelamento não é cobrado',
      },
      r.holiday == HolidayRule.noCharge ? 'feriado não é cobrado' : 'feriado é cobrado',
    ];
    return Row(children: [
      const Icon(Icons.rule_rounded, size: 18, color: CF.muted),
      const SizedBox(width: 8),
      Expanded(
        child: Text('Suas regras: ${parts.join(' e ')}.',
            style: CF.body(14, color: CF.muted)),
      ),
      if (onOpenRules != null) TextButton(onPressed: onOpenRules, child: const Text('Mudar regras')),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Cartão do aluno
// ---------------------------------------------------------------------------

class StudentBillCard extends StatelessWidget {
  const StudentBillCard({super.key, required this.plan});
  final StudentPlan plan;

  @override
  Widget build(BuildContext context) {
    final store = BillingStore.instance;
    final bill = store.bill(plan);
    final status = store.status(plan);
    final received = store.received(plan.id);
    final remaining = store.remaining(plan);
    final due = store.dueDate(plan);
    final (fg, bg) = CF.forStatus(status);
    final unpaid = status != BillStatus.paid && status != BillStatus.nothing;
    final group = store.groupFor(plan);

    final detail = billSummary(bill, _t);

    return Material(
      color: CF.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => openBillDetail(context, plan),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: status == BillStatus.overdue ? CF.red.withValues(alpha: .45) : CF.line),
          ),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border(top: BorderSide(color: fg, width: 3)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: bg,
                child: Text(initialsOf(plan.name), style: CF.body(15, color: fg, weight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(plan.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: CF.body(18, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${plan.service} · ${plan.hasRoutine ? routineText(plan) : '${_t.sessionsTitle} avuls${_t.g('as', 'os')}'}',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: CF.body(14, color: CF.muted)),
                ]),
              ),
              const SizedBox(width: 8),
              StatusPill(status),
            ]),
            const SizedBox(height: 14),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(money(bill.total), style: CF.score(34)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text('no mês', style: CF.body(14, color: CF.muted)),
                  ]),
                  const SizedBox(height: 4),
                  Text(detail, style: CF.body(14, color: CF.muted)),
                  if (store.hasSecondPix)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(children: [
                        const Icon(Icons.pix_rounded, size: 14, color: CF.pix),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text('Pix: ${store.pixFor(plan).label}',
                              style: CF.body(13.5, color: CF.pix, weight: FontWeight.w700)),
                        ),
                      ]),
                    ),
                ]),
              ),
              if (status != BillStatus.nothing)
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(status == BillStatus.paid ? 'Pago' : 'Vence', style: CF.body(13, color: CF.muted)),
                Text(
                  status == BillStatus.paid && store.payments(plan.id).isNotEmpty
                      ? ddmm(store.payments(plan.id).last.date)
                      : ddmm(due),
                  style: CF.score(22, color: status == BillStatus.overdue ? CF.red : CF.text),
                ),
              ]),
            ]),
            if (received > 0 && unpaid) ...[
              const SizedBox(height: 10),
              _PartialBar(received: received, total: bill.total, remaining: remaining),
            ],
            if (group != null) ...[
              const SizedBox(height: 10),
              _FamilyNote(plan: plan, group: group),
            ],
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Ver ${_t.sessions} e cálculo',
                      style: CF.body(15, color: CF.blue, weight: FontWeight.w600)),
                  const Icon(Icons.chevron_right_rounded, size: 20, color: CF.blue),
                ]),
                if (!unpaid) Row(mainAxisSize: MainAxisSize.min, children: [
                  if (store.payments(plan.id).isNotEmpty) ...[
                    TextButton.icon(
                      onPressed: () => confirmUndoPayment(context, plan),
                      style: TextButton.styleFrom(foregroundColor: CF.red, minimumSize: const Size(0, 40)),
                      icon: const Icon(Icons.cancel_outlined, size: 18),
                      label: const Text('Cancelar pagamento'),
                    ),
                    const SizedBox(width: 6),
                  ],
                  _MoreMenu(plan: plan),
                ]),
              ],
            ),
            if (unpaid && received > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => confirmUndoPayment(context, plan),
                  style: TextButton.styleFrom(foregroundColor: CF.red, minimumSize: const Size(0, 40)),
                  icon: const Icon(Icons.cancel_outlined, size: 18),
                  label: const Text('Cancelar pagamento'),
                ),
              ),
            if (unpaid) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openPaymentSheet(context, plan),
                    icon: const Icon(Icons.payments_rounded, size: 18),
                    label: const Text('Recebi'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openPixSheet(context, plan),
                    style: OutlinedButton.styleFrom(foregroundColor: CF.pix),
                    icon: const Icon(Icons.pix_rounded, size: 18),
                    label: const Text('Pix'),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => openWhatsAppBilling(context, plan),
                    style: FilledButton.styleFrom(backgroundColor: CF.whatsapp),
                    icon: const Icon(Icons.chat_rounded, size: 18),
                    label: Text(group == null ? 'Cobrar no WhatsApp' : 'Cobrar ${group.payerFirst}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
                _MoreMenu(plan: plan),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Quadro do responsável financeiro dentro do cartão de cobrança.
class _FamilyNote extends StatelessWidget {
  const _FamilyNote({required this.plan, required this.group});
  final StudentPlan plan;
  final PayGroup group;

  @override
  Widget build(BuildContext context) {
    final store = BillingStore.instance;
    final head = group.isHead(plan);
    final total = store.groupTotal(group);
    final left = store.groupRemaining(group);
    final others = [for (final m in group.members) if (m.id != plan.id) m];
    final String title;
    if (group.head == null) {
      title = 'Responsável: ${group.payerName}';
    } else if (head) {
      title = 'Responsável financeiro: paga também por ${others.map((m) => m.name.split(' ').first).join(', ')}';
    } else {
      title = 'Pago por ${group.payerName}: entra na cobrança de ${group.payerFirst}';
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CF.violetBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CF.violet.withValues(alpha: .25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.family_restroom_rounded, size: 18, color: CF.violet),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: CF.body(14, color: CF.violet, weight: FontWeight.w700, height: 1.3))),
        ]),
        if (head || group.head == null) ...[
          const SizedBox(height: 6),
          for (final m in group.members)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(children: [
                Expanded(
                  child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: CF.body(14, color: CF.text)),
                ),
                Text(money(store.bill(m).total), style: CF.body(14, weight: FontWeight.w600)),
              ]),
            ),
          const Divider(height: 14),
          Row(children: [
            Expanded(child: Text('Total da conta', style: CF.body(14, weight: FontWeight.w700))),
            Text(money(total), style: CF.score(20)),
          ]),
          if (left > 0 && left < total)
            Text('Falta ${money(left)}', textAlign: TextAlign.end, style: CF.body(13, color: CF.amber, weight: FontWeight.w600)),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Total da conta: ${money(total)}. "Recebi", "Pix" e "Cobrar" valem para a conta toda.',
                style: CF.body(13, color: CF.muted, height: 1.3)),
          ),
      ]),
    );
  }
}

class _PartialBar extends StatelessWidget {
  const _PartialBar({required this.received, required this.total, required this.remaining});
  final double received, total, remaining;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GrowingBar(
          value: total <= 0 ? 0 : (received / total).clamp(0.0, 1.0).toDouble(),
          backgroundColor: CF.amberBg,
          color: CF.green,
        ),
        const SizedBox(height: 6),
        Text('Recebido ${money(received)} · falta ${money(remaining)}',
            style: CF.body(14, color: CF.amber, weight: FontWeight.w600)),
      ]);
}

/// Cobranças em tabela, para o computador.
class _BillingTable extends StatelessWidget {
  const _BillingTable({required this.plans});
  final List<StudentPlan> plans;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 1150 ? _detailed(context) : _simple(context),
      );

  /// Computador com tela larga: as contas do mês coluna por coluna, como no Coach Flow Pessoal.
  Widget _detailed(BuildContext context) {
    final store = BillingStore.instance;
    final t = _t;
    final bills = [for (final p in plans) store.bill(p)];
    final statuses = [for (final p in plans) store.status(p)];
    double sum(double Function(int i) f) => [for (var i = 0; i < plans.length; i++) f(i)].fold(0.0, (a, b) => a + b);
    int count(int Function(MonthBill b) f) => bills.fold(0, (a, b) => a + f(b));
    Widget n(int v, {Color? color}) => Text('$v',
        style: CF.body(15, weight: FontWeight.w600, color: v == 0 ? CF.muted : (color ?? CF.text)));
    Widget bold(int v) => Text('$v', style: CF.body(15, weight: FontWeight.w700));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      WideTable(
        columns: [
          TableCol(t.clientTitle, flex: 4),
          const TableCol('Prev.', flex: 1, end: true),
          const TableCol('Fer.', flex: 1, end: true),
          const TableCol('Faltas', flex: 1, end: true),
          const TableCol('Rem.', flex: 1, end: true),
          const TableCol('Créd.', flex: 1, end: true),
          const TableCol('Desconto', flex: 2, end: true),
          const TableCol('Valor do mês', flex: 2, end: true),
          const TableCol('Recebido', flex: 2, end: true),
          const TableCol('Situação', flex: 2),
          const TableCol('', width: 300, end: true),
        ],
        highlight: (i) => statuses[i] == BillStatus.overdue,
        onTapRow: (i) => openBillDetail(context, plans[i]),
        rows: [
          for (var i = 0; i < plans.length; i++)
            () {
              final p = plans[i];
              final b = bills[i];
              final st = statuses[i];
              final left = store.remaining(p);
              return <Widget>[
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: CF.body(16, weight: FontWeight.w700)),
                  Text('${planPriceText(p, t)} · ${routineText(p)}',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: CF.body(13, color: CF.muted)),
                ]),
                n(b.routineCount + b.extras),
                n(b.holidays),
                n(b.cancelledCharged + b.cancelledWaived, color: CF.red),
                n(b.movedOut + b.makeUps, color: CF.violet),
                n(b.credits, color: CF.blue),
                b.discountLessons > 0
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: CF.amberBg, borderRadius: BorderRadius.circular(999)),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('−${b.discountLessons} (${money(b.discountValue)})',
                              style: CF.body(13, weight: FontWeight.w700, color: CF.amber)),
                        ),
                      )
                    : Text('—', style: CF.body(15, color: CF.muted)),
                FittedBox(fit: BoxFit.scaleDown, child: Text(money(b.total), style: CF.score(22))),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(money(store.received(p.id)),
                        style: CF.body(15, color: CF.green, weight: FontWeight.w600)),
                  ),
                  if (left > 0)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('falta ${money(left)}', style: CF.body(13, color: CF.amber, weight: FontWeight.w600)),
                    ),
                ]),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  StatusPill(st),
                  Text('vence ${ddmm(store.dueDate(p))}',
                      style: CF.body(13, color: st == BillStatus.overdue ? CF.red : CF.muted)),
                ]),
                _rowActions(context, p, st),
              ];
            }(),
        ],
        footer: [
          Text('Total · ${plans.length} ${plans.length == 1 ? t.client : t.clients}',
              style: CF.body(15, weight: FontWeight.w700)),
          bold(count((b) => b.routineCount + b.extras)),
          bold(count((b) => b.holidays)),
          bold(count((b) => b.cancelledCharged + b.cancelledWaived)),
          bold(count((b) => b.movedOut + b.makeUps)),
          bold(count((b) => b.credits)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(money(bills.fold(0.0, (a, b) => a + b.discountValue)),
                style: CF.body(14, weight: FontWeight.w700, color: CF.amber)),
          ),
          FittedBox(fit: BoxFit.scaleDown, child: Text(money(sum((i) => bills[i].total)), style: CF.score(22))),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(money(sum((i) => store.received(plans[i].id))),
                style: CF.body(15, color: CF.green, weight: FontWeight.w700)),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'Prev. = ${t.sessions} previst${t.g('a', 'o')}s · Fer. = feriados · Faltas = faltas e cancelamentos · '
        'Rem. = remarcad${t.g('a', 'o')}s e reposições · Créd. = créditos · '
        'Desconto = faltas cobradas no mês anterior. Toque na linha para ver o cálculo.',
        style: CF.body(13, color: CF.muted),
      ),
    ]);
  }

  Widget _rowActions(BuildContext context, StudentPlan p, BillStatus st) {
    final unpaid = st != BillStatus.paid && st != BillStatus.nothing;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (unpaid) ...[
          OutlinedButton(
            onPressed: () => openPaymentSheet(context, p),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
            child: const Text('Recebi'),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            onPressed: () => openPixSheet(context, p),
            style: OutlinedButton.styleFrom(
              foregroundColor: CF.pix,
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            icon: const Icon(Icons.pix_rounded, size: 16),
            label: const Text('Pix'),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            onPressed: () => openWhatsAppBilling(context, p),
            style: FilledButton.styleFrom(
              backgroundColor: CF.whatsapp,
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            icon: const Icon(Icons.chat_rounded, size: 16),
            label: const Text('Cobrar'),
          ),
        ],
        _MoreMenu(plan: p),
      ]),
    );
  }

  Widget _simple(BuildContext context) {
    final store = BillingStore.instance;
    final t = _t;
    final bills = [for (final p in plans) store.bill(p)];
    final statuses = [for (final p in plans) store.status(p)];
    double sum(double Function(int i) f) => [for (var i = 0; i < plans.length; i++) f(i)].fold(0.0, (a, b) => a + b);
    final total = sum((i) => bills[i].total);
    final received = sum((i) => store.received(plans[i].id));
    final open = sum((i) => store.remaining(plans[i]));
    return WideTable(
      columns: [
        TableCol(t.clientTitle, flex: 4),
        const TableCol('Cálculo', flex: 4),
        const TableCol('Valor do mês', flex: 2, end: true),
        const TableCol('Recebido', flex: 2, end: true),
        const TableCol('Falta', flex: 2, end: true),
        const TableCol('Vence', flex: 1),
        const TableCol('Situação', flex: 2),
        const TableCol('', width: 360, end: true),
      ],
      highlight: (i) => statuses[i] == BillStatus.overdue,
      onTapRow: (i) => openBillDetail(context, plans[i]),
      rows: [
        for (var i = 0; i < plans.length; i++)
          () {
            final p = plans[i];
            final b = bills[i];
            final st = statuses[i];
            final unpaid = st != BillStatus.paid && st != BillStatus.nothing;
            final left = store.remaining(p);
            return <Widget>[
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: CF.body(16, weight: FontWeight.w700)),
                Text(p.service, maxLines: 1, overflow: TextOverflow.ellipsis, style: CF.body(13, color: CF.muted)),
              ]),
              Text(billSummary(b, t), maxLines: 2, overflow: TextOverflow.ellipsis, style: CF.body(14, color: CF.muted)),
              Text(money(b.total), style: CF.score(22)),
              Text(money(store.received(p.id)), style: CF.body(15, color: CF.green, weight: FontWeight.w600)),
              Text(left > 0 ? money(left) : '—',
                  style: CF.body(15, color: left > 0 ? CF.amber : CF.muted, weight: FontWeight.w600)),
              Text(ddmm(store.dueDate(p)),
                  style: CF.body(15, color: st == BillStatus.overdue ? CF.red : CF.text, weight: FontWeight.w600)),
              StatusPill(st),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (unpaid) ...[
                  OutlinedButton(
                    onPressed: () => openPaymentSheet(context, p),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
                    child: const Text('Recebi'),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () => openPixSheet(context, p),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: CF.pix,
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: const Icon(Icons.pix_rounded, size: 16),
                    label: const Text('Pix'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    onPressed: () => openWhatsAppBilling(context, p),
                    style: FilledButton.styleFrom(
                      backgroundColor: CF.whatsapp,
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: const Icon(Icons.chat_rounded, size: 16),
                    label: const Text('Cobrar'),
                  ),
                ],
                _MoreMenu(plan: p),
              ])),
            ];
          }(),
      ],
      footer: [
        Text('Total · ${plans.length} ${plans.length == 1 ? t.client : t.clients}',
            style: CF.body(15, weight: FontWeight.w700)),
        const SizedBox(),
        Text(money(total), style: CF.score(22)),
        Text(money(received), style: CF.body(15, color: CF.green, weight: FontWeight.w700)),
        Text(money(open), style: CF.body(15, color: CF.amber, weight: FontWeight.w700)),
      ],
    );
  }
}

class _MoreMenu extends StatelessWidget {
  const _MoreMenu({required this.plan});
  final StudentPlan plan;

  @override
  Widget build(BuildContext context) {
    final store = BillingStore.instance;
    final hasPayments = store.payments(plan.id).isNotEmpty;
    return PopupMenuButton<String>(
      tooltip: 'Mais ações',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: CF.blue.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: CF.blue.withValues(alpha: .35)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Mais ações', style: CF.body(14, color: CF.blue, weight: FontWeight.w700)),
          const SizedBox(width: 2),
          const Icon(Icons.expand_more_rounded, size: 20, color: CF.blue),
        ]),
      ),
      onSelected: (v) {
        switch (v) {
          case 'pay':
            openPaymentSheet(context, plan);
          case 'vacation':
            openVacationSheet(context, plan);
          case 'due':
            openDueDayDialog(context, plan);
          case 'undo':
            confirmUndoPayment(context, plan);
          case 'whatsapp':
            openWhatsAppBilling(context, plan);
          case 'pix':
            openPixSheet(context, plan);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'pay', child: Text('Registrar pagamento')),
        const PopupMenuItem(value: 'whatsapp', child: Text('Enviar resumo no WhatsApp')),
        const PopupMenuItem(value: 'pix', child: Text('Pix com o valor')),
        const PopupMenuItem(value: 'vacation', child: Text('Férias ou ausência')),
        const PopupMenuItem(value: 'due', child: Text('Mudar dia de vencimento')),
        if (hasPayments) const PopupMenuItem(value: 'undo', child: Text('Cancelar pagamento')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Detalhe: como chegamos ao valor + aulas do mês
// ---------------------------------------------------------------------------

Future<void> openBillDetail(BuildContext context, StudentPlan plan) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .92,
        minChildSize: .5,
        maxChildSize: .97,
        builder: (context, scroll) => _BillDetail(planId: plan.id, scroll: scroll),
      ),
    );

class _BillDetail extends StatelessWidget {
  const _BillDetail({required this.planId, required this.scroll});
  final String planId;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final store = BillingStore.instance;
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final plan = store.plan(planId);
        final bill = store.bill(plan);
        final status = store.status(plan);
        final received = store.received(plan.id);
        final payments = store.payments(plan.id);
        final steps = explainBill(bill, _t);
        final month = monthNames[bill.month - 1];
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(plan.name, style: CF.body(24, weight: FontWeight.w700)),
                    Text('${capitalize(month)} de ${bill.year} · ${plan.service}',
                        style: CF.body(15, color: CF.muted)),
                  ]),
                ),
                StatusPill(status),
              ]),
              const SizedBox(height: 18),
              _Section(
                title: 'Como chegamos a esse valor',
                child: Column(children: [
                  for (final s in steps) _StepRow(step: s),
                  if (received > 0) ...[
                    const Divider(height: 22),
                    _StepRow(step: BillStep('Já recebido', '− ${money(received)}', kind: BillStepKind.minus)),
                    _StepRow(
                      step: BillStep('Falta receber', money(store.remaining(plan)), kind: BillStepKind.total),
                    ),
                  ],
                ]),
              ),
              const SizedBox(height: 14),
              _Section(
                title: '${_t.sessionsTitle} de $month',
                subtitle: 'Toque em ${_t.g('uma', 'um')} ${_t.session} para marcar falta, remarcação ou crédito.',
                child: LayoutBuilder(builder: (context, box) {
                  final columns = box.maxWidth >= 560 ? 6 : 4;
                  const gap = 8.0;
                  final w = (box.maxWidth - gap * (columns - 1)) / columns;
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (bill.lines.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          'Nenhum${_t.g('a', '')} ${_t.session} marcad${_t.g('a', 'o')} em $month.',
                          style: CF.body(15, color: CF.muted),
                        ),
                      ),
                    Wrap(spacing: gap, runSpacing: gap, children: [
                      for (final line in bill.lines)
                        SizedBox(
                          width: w,
                          child: _LessonTile(line: line, onTap: () => openLessonEditor(context, plan, line)),
                        ),
                    ]),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _addExtra(context, plan, bill),
                        icon: const Icon(Icons.add_rounded, size: 20),
                        label: Text(plan.hasRoutine
                            ? 'Marcar ${_t.session} avuls${_t.g('a', 'o')}'
                            : 'Marcar ${_t.session}'),
                      ),
                    ),
                  ]);
                }),
              ),
              const SizedBox(height: 14),
              LayoutBuilder(builder: (context, box) {
                final vacation = OutlinedButton.icon(
                  onPressed: () => openVacationSheet(context, plan),
                  icon: const Icon(Icons.beach_access_rounded, size: 18),
                  label: const Text('Férias ou ausência'),
                );
                final pay = FilledButton.icon(
                  onPressed: status == BillStatus.paid ? null : () => openPaymentSheet(context, plan),
                  icon: const Icon(Icons.payments_rounded, size: 18),
                  label: const Text('Registrar pagamento'),
                );
                if (box.maxWidth < 440) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    pay,
                    const SizedBox(height: 8),
                    vacation,
                  ]);
                }
                return Row(children: [
                  Expanded(child: vacation),
                  const SizedBox(width: 10),
                  Expanded(child: pay),
                ]);
              }),
              if (payments.isNotEmpty) ...[
                const SizedBox(height: 14),
                _Section(
                  title: 'Pagamentos deste mês',
                  child: Column(children: [
                    for (final p in payments)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(children: [
                          const Icon(Icons.check_circle_rounded, color: CF.green, size: 20),
                          const SizedBox(width: 10),
                          Expanded(child: Text('${ddmm(p.date)} · ${p.method}', style: CF.body(15))),
                          Text(money(p.amount), style: CF.score(20)),
                        ]),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => confirmUndoPayment(context, plan),
                        child: const Text('Cancelar pagamento'),
                      ),
                    ),
                  ]),
                ),
              ],
            ]),
          ),
        );
      },
    );
  }
}

Future<void> _addExtra(BuildContext context, StudentPlan plan, MonthBill bill) async {
  final store = BillingStore.instance;
  final first = DateTime(bill.year, bill.month, 1);
  final last = DateTime(bill.year, bill.month + 1, 0);
  final today = store.today;
  final initial = today.isBefore(first) || today.isAfter(last) ? first : today;
  final picked = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(bill.year - 1, 1, 1),
    lastDate: DateTime(bill.year + 1, 12, 31),
    helpText: 'Data ${_t.ofSession}',
  );
  if (picked == null || !context.mounted) return;
  final error = store.addExtra(plan.id, picked);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(error ??
        '${_t.sessionTitle} de ${ddmm(picked)} marcad${_t.g('a', 'o')}. A conta já foi refeita.'),
  ));
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: CF.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: CF.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: CF.body(18, weight: FontWeight.w700)),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(subtitle!, style: CF.body(14, color: CF.muted)),
          ],
          const SizedBox(height: 12),
          child,
        ]),
      );
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step});
  final BillStep step;

  @override
  Widget build(BuildContext context) {
    final isTotal = step.kind == BillStepKind.total;
    final isResult = step.kind == BillStepKind.result;
    final color = switch (step.kind) {
      BillStepKind.minus => CF.red,
      BillStepKind.plus => CF.green,
      _ => CF.text,
    };
    final row = Padding(
      padding: EdgeInsets.symmetric(vertical: isTotal ? 10 : 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Text(step.label,
              style: CF.body(isTotal ? 16 : 15,
                  color: step.value.isEmpty ? CF.muted : CF.text,
                  weight: isTotal || isResult ? FontWeight.w700 : FontWeight.w400)),
        ),
        if (step.value.isNotEmpty) ...[
          const SizedBox(width: 12),
          Text(step.value,
              style: isTotal
                  ? CF.score(28)
                  : CF.body(15, color: color, weight: isResult ? FontWeight.w700 : FontWeight.w600)),
        ],
      ]),
    );
    if (!isTotal && !isResult) return row;
    return Column(children: [const Divider(height: 14), row]);
  }
}

String _tileLabel(LessonLine line) {
  if (line.isExtra && line.outcome == LessonOutcome.charged) return _t.g('Marcada', 'Marcado');
  final note = line.record?.note ?? '';
  if (line.outcome == LessonOutcome.cancelledWaived && (note == 'Férias' || note == 'Viagem')) return note;
  return line.outcome.label(_t);
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({required this.line, required this.onTap});
  final LessonLine line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = CF.forOutcome(line.outcome);
    final struck = line.outcome == LessonOutcome.cancelledWaived ||
        line.outcome == LessonOutcome.movedOut ||
        line.outcome == LessonOutcome.holiday;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(weekdayShort[line.date.weekday - 1], style: CF.body(12, color: fg)),
            Text(
              line.date.day.toString().padLeft(2, '0'),
              style: CF.score(26, color: fg).copyWith(
                decoration: struck ? TextDecoration.lineThrough : null,
                decorationColor: fg,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(_tileLabel(line),
                  maxLines: 1, style: CF.body(12, color: fg, weight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Editar uma aula
// ---------------------------------------------------------------------------

Future<void> openLessonEditor(BuildContext context, StudentPlan plan, LessonLine line) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // O espaço do teclado é lido do contexto da própria janela (sheetContext):
      // assim ela sobe junto com o teclado e o botão Salvar continua visível.
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: _LessonEditor(plan: plan, line: line),
      ),
    );

class _LessonEditor extends StatefulWidget {
  const _LessonEditor({required this.plan, required this.line});
  final StudentPlan plan;
  final LessonLine line;

  @override
  State<_LessonEditor> createState() => _LessonEditorState();
}

class _LessonEditorState extends State<_LessonEditor> {
  final store = BillingStore.instance;
  late LessonStatus status = _initialStatus();
  late bool? charge = widget.line.record?.charge;
  late bool credit = widget.line.record?.credit ?? false;
  late DateTime? newDate = widget.line.record?.newDate;
  late final note = TextEditingController(text: widget.line.record?.note ?? '');
  String? error;

  LessonStatus _initialStatus() {
    final s = widget.line.record?.status ?? LessonStatus.scheduled;
    return s == LessonStatus.rescheduled ? LessonStatus.scheduled : s;
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  bool get _cancelChargeValue => charge ?? store.rules.cancel != CancelRule.waive;

  /// Horário só desta data; `null` usa o horário fixo do dia.
  late String? timeOverride = widget.line.record?.time;
  String? get _routineTime => widget.plan.times[widget.line.date.weekday];

  Future<void> _pickTime() async {
    final current = timeOverride ?? _routineTime ?? '08:00';
    final parts = current.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.tryParse(parts[0]) ?? 8, minute: int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0),
      helpText: status == LessonStatus.moved ? 'Horário na nova data' : 'Horário só nesta data',
    );
    if (picked != null) {
      setState(() => timeOverride =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
    }
  }

  Widget _timeRow() {
    final effective = timeOverride ?? _routineTime;
    final custom = timeOverride != null && timeOverride != _routineTime;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: CF.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CF.line),
      ),
      child: Row(children: [
        const Icon(Icons.schedule_rounded, size: 20, color: CF.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(effective == null ? 'Sem horário definido' : 'Horário: $effective',
                style: CF.body(16, weight: FontWeight.w700)),
            if (custom && _routineTime != null)
              Text('Só nesta data. O fixo é $_routineTime.', style: CF.body(13, color: CF.muted)),
          ]),
        ),
        if (custom && _routineTime != null)
          TextButton(onPressed: () => setState(() => timeOverride = null), child: const Text('Usar o fixo')),
        TextButton(onPressed: _pickTime, child: const Text('Mudar')),
      ]),
    );
  }

  static bool _isPlainExtra(LessonRecord r) =>
      r.extra && r.status == LessonStatus.scheduled && !r.credit && r.charge == null;

  String get _chargeNote {
    final model = widget.plan.model;
    if (model == BillingModel.monthly) return 'Na mensalidade, o valor do mês não muda.';
    if (model == BillingModel.package) return 'Conta como ${_t.session} usad${_t.g('a', 'o')} do pacote.';
    if (store.rules.cancel == CancelRule.compensate) {
      return 'Entra na conta deste mês e vira 1 ${_t.session} de desconto em $_nextMonthName.';
    }
    return 'Entra na conta deste mês normalmente.';
  }

  String get _nextMonthName {
    final d = widget.line.date;
    return monthNames[DateTime(d.year, d.month + 1).month - 1];
  }

  Future<void> _pickDate() async {
    final d = widget.line.date;
    final picked = await showDatePicker(
      context: context,
      initialDate: newDate ?? d.add(const Duration(days: 1)),
      firstDate: DateTime(d.year, d.month - 2),
      lastDate: DateTime(d.year, d.month + 3, 0),
      helpText: 'Nova data',
    );
    if (picked != null) setState(() => newDate = picked);
  }

  void _save() {
    final record = LessonRecord(
      status: status,
      charge: status == LessonStatus.cancelled
          ? _cancelChargeValue
          : (status == LessonStatus.moved ? false : (credit ? false : null)),
      credit: status == LessonStatus.moved || status == LessonStatus.cancelled ? false : credit,
      newDate: status == LessonStatus.moved ? newDate : null,
      note: note.text.trim(),
      time: timeOverride == _routineTime && status != LessonStatus.moved ? null : timeOverride,
    );
    final message = store.saveLesson(widget.plan.id, widget.line.date, record);
    if (message != null) {
      setState(() => error = message);
      return;
    }
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${_t.sessionTitle} de ${ddmm(widget.line.date)} ${_t.g('atualizada', 'atualizado')}. A conta já foi refeita.')),
    );
  }

  void _clear() {
    store.clearLesson(widget.plan.id, widget.line.date);
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${_t.sessionTitle} de ${ddmm(widget.line.date)} voltou ao normal.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final d = line.date;
    final time = line.time.isEmpty ? '' : ' · ${line.time}';
    final holiday = store.holidayOn(d);

    if (line.isMakeUp) return _makeUpView(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${weekdayLong[d.weekday - 1]}, ${ddmm(d)}$time', style: CF.body(22, weight: FontWeight.w700)),
            Text(widget.plan.name, style: CF.body(15, color: CF.muted)),
            if (holiday != null && holiday.noClass && store.rules.holiday == HolidayRule.noCharge) ...[
              const SizedBox(height: 12),
              _InfoBox(
                icon: Icons.event_busy_rounded,
                text: '${holiday.name}: pela sua regra, não há ${_t.session} nem cobrança neste dia.',
              ),
            ],
            const SizedBox(height: 16),
            Text('O que aconteceu?', style: CF.body(16, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in const [
                LessonStatus.scheduled,
                LessonStatus.completed,
                LessonStatus.cancelled,
                LessonStatus.moved,
              ])
                ChoiceChip(
                  label: Text(s.label(_t)),
                  selected: status == s,
                  showCheckmark: false,
                  selectedColor: CF.brand,
                  labelStyle: CF.body(15, weight: FontWeight.w600, color: status == s ? Colors.white : CF.text),
                  onSelected: (_) => setState(() {
                    status = s;
                    error = null;
                  }),
                ),
            ]),
            const SizedBox(height: 12),
            _timeRow(),
            const SizedBox(height: 10),
            if (status == LessonStatus.cancelled)
              _SwitchBox(
                title: 'Cobrar ${_t.g('esta', 'este')} ${_t.session}',
                subtitle: _cancelChargeValue
                    ? _chargeNote
                    : 'Não entra na conta deste mês.',
                value: _cancelChargeValue,
                onChanged: (v) => setState(() => charge = v),
              ),
            if (status == LessonStatus.moved) ...[
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text(newDate == null ? 'Escolher a nova data' : 'Nova data: ${ddmm(newDate!)}'),
              ),
              const SizedBox(height: 6),
              Text(
                newDate != null && (newDate!.month != d.month || newDate!.year != d.year)
                    ? (store.rules.move == MoveRule.chargeNewMonth
                        ? '${_t.sessionTitle} sai da conta deste mês e entra na conta de ${monthNames[newDate!.month - 1]}.'
                        : '${_t.sessionTitle} continua na conta deste mês; a reposição não é cobrada de novo.')
                    : '${_t.sessionTitle} sai desta data e entra na nova data.',
                style: CF.body(14, color: CF.muted),
              ),
            ],
            if (status == LessonStatus.scheduled || status == LessonStatus.completed)
              _SwitchBox(
                title: 'Transformar em crédito',
                subtitle: credit
                    ? '${_t.g('Esta', 'Este')} ${_t.session} não será ${_t.g('cobrada', 'cobrado')} e fica registrad${_t.g('a', 'o')} como crédito.'
                    : 'Use quando ${_t.theSession} já foi ${_t.g('paga', 'pago')} antes.',
                value: credit,
                onChanged: (v) => setState(() => credit = v),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              minLines: 2,
              maxLines: 4,
              // Ao digitar, rola até deixar o botão Salvar à vista logo abaixo.
              scrollPadding: const EdgeInsets.only(bottom: 140),
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Observação (opcional)'),
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(error!, style: CF.body(15, color: CF.red, weight: FontWeight.w600)),
            ],
            const SizedBox(height: 18),
            // Em tela estreita os botões descem de linha; o Salvar nunca sai da tela.
            Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, runSpacing: 8, children: [
              if (line.record != null && !_isPlainExtra(line.record!))
                TextButton(onPressed: _clear, child: const Text('Voltar ao normal')),
              if (line.isExtra)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: CF.red),
                  onPressed: () {
                    store.removeExtra(widget.plan.id, line.date);
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('${_t.sessionTitle} de ${ddmm(line.date)} desmarcad${_t.g('a', 'o')}.'),
                    ));
                  },
                  child: const Text('Desmarcar'),
                ),
              FilledButton(onPressed: _save, child: Text('Salvar ${_t.session}')),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _makeUpView(BuildContext context) {
    final line = widget.line;
    final origin = line.record?.originDate;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${weekdayLong[line.date.weekday - 1]}, ${ddmm(line.date)}', style: CF.body(22, weight: FontWeight.w700)),
        Text(widget.plan.name, style: CF.body(15, color: CF.muted)),
        const SizedBox(height: 14),
        _InfoBox(
          icon: Icons.swap_horiz_rounded,
          text: origin == null
              ? 'Reposição de ${_t.theSession} remarcad${_t.g('a', 'o')}.'
              : 'Reposição ${_t.ofSession} de ${ddmm(origin)}. ${line.outcome.isCharged ? 'É cobrada nesta data.' : 'Já foi cobrada no mês original.'}',
        ),
        const SizedBox(height: 18),
        Row(children: [
          TextButton(
            onPressed: () {
              store.clearLesson(widget.plan.id, line.date);
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Remarcação desfeita. ${_t.sessionTitle} voltou para a data original.')),
              );
            },
            child: const Text('Desfazer remarcação'),
          ),
          const Spacer(),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar')),
        ]),
      ]),
    );
  }
}

class _SwitchBox extends StatelessWidget {
  const _SwitchBox({required this.title, required this.subtitle, required this.value, required this.onChanged});
  final String title, subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Material(
        color: CF.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: CF.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
          value: value,
          onChanged: onChanged,
          activeTrackColor: CF.brand,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(title, style: CF.body(16, weight: FontWeight.w700)),
          subtitle: Text(subtitle, style: CF.body(14, color: CF.muted)),
        ),
      );
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: CF.greyBg, borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: CF.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: CF.body(15, color: CF.text))),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Férias ou ausência
// ---------------------------------------------------------------------------

Future<void> openVacationSheet(BuildContext context, StudentPlan plan) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _VacationSheet(plan: plan, messengerContext: context),
    );

class _VacationSheet extends StatefulWidget {
  const _VacationSheet({required this.plan, required this.messengerContext});
  final StudentPlan plan;
  final BuildContext messengerContext;

  @override
  State<_VacationSheet> createState() => _VacationSheetState();
}

class _VacationSheetState extends State<_VacationSheet> {
  final store = BillingStore.instance;
  DateTimeRange? range;
  String reason = 'Férias';

  Future<void> _pick() async {
    final m = store.selectedMonth;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(m.year - 1, 1, 1),
      lastDate: DateTime(m.year + 1, 12, 31),
      initialDateRange: range,
      currentDate: store.today,
      helpText: 'Período de ausência',
    );
    if (picked != null) setState(() => range = picked);
  }

  @override
  Widget build(BuildContext context) {
    final dates = range == null ? <DateTime>[] : store.vacationPreview(widget.plan.id, range!.start, range!.end);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Férias ou ausência', style: CF.body(22, weight: FontWeight.w700)),
            Text(
              '${_t.g('As', 'Os')} ${_t.sessions} de ${widget.plan.name.split(' ').first} no período '
              'são ${_t.g('canceladas', 'cancelados')} sem cobrança, de uma vez só.',
              style: CF.body(15, color: CF.muted),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.date_range_rounded, size: 18),
              label: Text(range == null
                  ? 'Escolher o período'
                  : 'De ${ddmm(range!.start)} até ${ddmm(range!.end)}'),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final r in const ['Férias', 'Viagem', 'Outro motivo'])
                ChoiceChip(
                  label: Text(r),
                  selected: reason == r,
                  showCheckmark: false,
                  selectedColor: CF.brand,
                  labelStyle: CF.body(15, weight: FontWeight.w600, color: reason == r ? Colors.white : CF.text),
                  onSelected: (_) => setState(() => reason = r),
                ),
            ]),
            const SizedBox(height: 14),
            if (range != null)
              _InfoBox(
                icon: dates.isEmpty ? Icons.info_outline_rounded : Icons.event_busy_rounded,
                text: dates.isEmpty
                    ? 'Nenhum${_t.g('a', '')} ${_t.session} cai nesse período. Nada vai mudar.'
                    : '${_t.count(dates.length)} sem cobrança: ${dates.map(ddmm).join(', ')}.',
              ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: dates.isEmpty
                  ? null
                  : () {
                      final before = store.applyVacation(widget.plan.id, range!.start, range!.end, reason);
                      Navigator.pop(context);
                      ScaffoldMessenger.of(widget.messengerContext).showSnackBar(SnackBar(
                        duration: const Duration(seconds: 8),
                        persist: false, // some sozinho, mesmo tendo o botão Desfazer
                        content: Text('${_t.count(dates.length)} marcad${_t.g('as', 'os')} como $reason.'),
                        action: SnackBarAction(
                          label: 'Desfazer',
                          onPressed: () => store.restore(widget.plan.id, before),
                        ),
                      ));
                    },
              child: Text(dates.isEmpty ? 'Aplicar' : 'Cancelar ${_t.count(dates.length)} sem cobrança'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Registrar pagamento
// ---------------------------------------------------------------------------

Future<void> openPaymentSheet(BuildContext context, StudentPlan plan) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: _PaymentSheet(plan: plan, messengerContext: context),
      ),
    );

class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({required this.plan, required this.messengerContext});
  final StudentPlan plan;
  final BuildContext messengerContext;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  final store = BillingStore.instance;

  /// Conta com responsável financeiro: o pagamento é do grupo todo.
  late final group = store.groupFor(widget.plan);
  late final amount = TextEditingController(
      text: _format(group != null ? store.groupRemaining(group!) : store.remaining(widget.plan)));
  String method = 'Pix';
  late DateTime date = store.today;
  String? error;

  static String _format(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

  double? _parse(String s) {
    final clean = s.replaceAll('R\$', '').replaceAll(' ', '').replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(clean);
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(date.year - 1),
      lastDate: DateTime(date.year + 1, 12, 31),
      helpText: 'Data do pagamento',
    );
    if (picked != null) setState(() => date = picked);
  }

  void _save() {
    final v = _parse(amount.text);
    if (v == null || v <= 0) {
      setState(() => error = 'Digite um valor maior que zero.');
      return;
    }
    final g = group;
    final entry = PaymentEntry(amount: v, date: date, method: method);
    if (g != null) {
      store.addGroupPayment(g, entry);
    } else {
      store.addPayment(widget.plan.id, entry);
    }
    Navigator.pop(context);
    final left = g != null ? store.groupRemaining(g) : store.remaining(widget.plan);
    final who = g != null ? 'A conta de ${g.payerFirst}' : widget.plan.name.split(' ').first;
    ScaffoldMessenger.of(widget.messengerContext).showSnackBar(SnackBar(
      content: Text(left <= 0
          ? 'Pagamento registrado. $who está em dia.'
          : 'Pagamento registrado. Ainda falta ${money(left)}.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final g = group;
    final total = g != null ? store.groupTotal(g) : store.bill(widget.plan).total;
    final remaining = g != null ? store.groupRemaining(g) : store.remaining(widget.plan);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Registrar pagamento', style: CF.body(22, weight: FontWeight.w700)),
            Text(
              g != null
                  ? 'Conta de ${g.payerName} (${g.members.map((m) => m.name.split(' ').first).join(', ')}) · '
                      '${money(total)}, falta ${money(remaining)}. O valor é dividido entre as pessoas da conta.'
                  : '${widget.plan.name} · conta de ${money(total)}, falta ${money(remaining)}',
              style: CF.body(15, color: CF.muted),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              style: CF.score(30),
              decoration: InputDecoration(
                labelText: 'Valor recebido',
                prefixText: 'R\$ ',
                prefixStyle: CF.score(30, color: CF.muted),
                helperText: 'Pode ser só uma parte. O restante continua em aberto.',
              ),
              onChanged: (_) => setState(() => error = null),
            ),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in const ['Pix', 'Dinheiro', 'Cartão', 'Transferência'])
                ChoiceChip(
                  label: Text(m),
                  selected: method == m,
                  showCheckmark: false,
                  selectedColor: CF.brand,
                  labelStyle: CF.body(15, weight: FontWeight.w600, color: method == m ? Colors.white : CF.text),
                  onSelected: (_) => setState(() => method = m),
                ),
            ]),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.event_rounded, size: 18),
              label: Text('Recebido em ${ddmm(date)}'),
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(error!, style: CF.body(15, color: CF.red, weight: FontWeight.w600)),
            ],
            const SizedBox(height: 18),
            FilledButton(onPressed: _save, child: const Text('Registrar pagamento')),
          ]),
        ),
      ),
    );
  }
}

Future<void> confirmUndoPayment(BuildContext context, StudentPlan plan) async {
  final store = BillingStore.instance;
  final list = store.payments(plan.id);
  if (list.isEmpty) return;
  var index = list.length - 1;
  if (list.length > 1) {
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Qual pagamento cancelar?', style: CF.body(20, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (var i = 0; i < list.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.check_circle_rounded, color: CF.green),
              title: Text('${money(list[i].amount)} · ${list[i].method}', style: CF.body(16, weight: FontWeight.w600)),
              subtitle: Text('Recebido em ${ddmm(list[i].date)}'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(ctx, i),
            ),
        ]),
      ),
    );
    if (picked == null) return;
    index = picked;
  }
  if (!context.mounted) return;
  final chosen = list[index];
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Cancelar pagamento?'),
      content: Text('O pagamento de ${money(chosen.amount)} (${chosen.method}) em ${ddmm(chosen.date)} será cancelado '
          'e o valor volta a ficar em aberto. Isso só corrige o registro no Léguno: nenhum dinheiro é devolvido.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Manter')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: CF.red),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Cancelar pagamento'),
        ),
      ],
    ),
  );
  if (ok == true) store.removePaymentAt(plan.id, index);
}

Future<void> openDueDayDialog(BuildContext context, StudentPlan plan) async {
  final input = TextEditingController(text: '${plan.dueDay}');
  final day = await showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Vencimento de ${plan.name.split(' ').first}'),
      content: TextField(
        controller: input,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(
          labelText: 'Dia do mês (1 a 31)',
          helperText: 'Em meses mais curtos, vale o último dia.',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            final n = int.tryParse(input.text);
            if (n != null && n >= 1 && n <= 31) Navigator.pop(ctx, n);
          },
          child: const Text('Salvar vencimento'),
        ),
      ],
    ),
  );
  input.dispose();
  if (day != null) BillingStore.instance.setDueDay(plan.id, day);
}

// ---------------------------------------------------------------------------
// WhatsApp
// ---------------------------------------------------------------------------

String billingMessage(StudentPlan plan, {String? payLink}) {
  final store = BillingStore.instance;
  final bill = store.bill(plan);
  final received = store.received(plan.id);
  final remaining = store.remaining(plan);
  final due = store.dueDate(plan);
  final pix = BillingStore.instance.pixFor(plan).key;
  final first = plan.name.split(' ').first;
  final b = StringBuffer()
    ..writeln('Olá, $first! Tudo bem?')
    ..writeln()
    ..writeln('Segue o resumo de ${monthNames[bill.month - 1]}:');
  switch (bill.model) {
    case BillingModel.perSession:
      b.writeln('• ${_t.count(bill.chargedLessons)} × ${money(bill.unitPrice)}');
    case BillingModel.hourly:
      b.writeln('• ${_t.count(bill.chargedLessons)} de ${durationText(plan.durationMinutes)} '
          '(${money(plan.rate)} por hora)');
    case BillingModel.monthly:
      b.writeln('• Mensalidade: ${money(plan.rate)}');
    case BillingModel.package:
      b.writeln(bill.packagesCharged > 0
          ? '• Novo pacote de ${_t.count(plan.packageSize)}: ${money(plan.rate)}'
          : '• Pacote em uso: restam ${_t.count(bill.packageRemaining)}');
  }
  if (bill.discountLessons > 0) {
    final prev = previousMonth(bill.year, bill.month);
    b.writeln('• Desconto da falta de ${monthNames[prev.month - 1]}: −${money(bill.discountValue).replaceFirst('−', '')}');
  }
  b.writeln('Total: ${money(bill.total)}');
  if (received > 0) {
    b
      ..writeln('Já recebido: ${money(received)}')
      ..writeln('Falta: ${money(remaining)}');
  }
  b.writeln('Vencimento: ${ddmm(due)}');
  // O WhatsApp barra mensagens com o código copia e cola: vai a chave e o link da página de pagamento.
  if (pix.isNotEmpty) b.writeln('Pix: $pix');
  if (payLink != null) {
    b
      ..writeln()
      ..writeln('Pague com um toque (Pix copia e cola e QR Code):')
      ..writeln(payLink);
  }
  b
    ..writeln()
    ..write('Qualquer dúvida, é só me chamar.');
  return b.toString();
}

/// Mensagem para o responsável financeiro: uma linha por pessoa e um Pix só com o total.
String groupBillingMessage(PayGroup g, {String? payLink}) {
  final store = BillingStore.instance;
  final month = store.selectedMonth;
  final total = store.groupTotal(g);
  final received = store.groupReceived(g);
  final remaining = store.groupRemaining(g);
  final pix = store.pixFor(g.members.first).key;
  final b = StringBuffer()
    ..writeln('Olá, ${g.payerFirst}! Tudo bem?')
    ..writeln()
    ..writeln('Segue o resumo de ${monthNames[month.month - 1]}:');
  for (final m in g.members) {
    final bill = store.bill(m);
    final who = m.name.split(' ').first;
    b.writeln(bill.total <= 0 ? '• $who: nada a cobrar' : '• $who: ${billSummary(bill, _t)} = ${money(bill.total)}');
  }
  b.writeln('Total: ${money(total)}');
  if (received > 0) {
    b
      ..writeln('Já recebido: ${money(received)}')
      ..writeln('Falta: ${money(remaining)}');
  }
  b.writeln('Vencimento: ${ddmm(store.groupDue(g))}');
  if (pix.isNotEmpty) b.writeln('Pix: $pix');
  if (payLink != null) {
    b
      ..writeln()
      ..writeln('Pague com um toque (Pix copia e cola e QR Code):')
      ..writeln(payLink);
  }
  b
    ..writeln()
    ..write('Qualquer dúvida, é só me chamar.');
  return b.toString();
}

Future<void> openWhatsAppBilling(BuildContext context, StudentPlan plan) async {
  Usage.track('cobranca_whatsapp');
  final store = BillingStore.instance;
  final group = store.groupFor(plan);
  final first = group?.members.first ?? plan;
  // Link da página de pagamento (o código Pix fica lá, não na mensagem).
  final payLink = await PayLinks.linkFor(
    clientId: first.id,
    payerFirst: group?.payerFirst ?? plan.name.split(' ').first,
    amount: group != null ? store.groupRemaining(group) : store.remaining(plan),
    due: group != null ? store.groupDue(group) : store.dueDate(plan),
    pixKey: store.pixFor(first).key,
    pixCode: group != null ? store.groupPixCode(group) : store.pixCodeFor(plan),
  );
  if (!context.mounted) return;
  final controller = TextEditingController(
      text: group != null ? groupBillingMessage(group, payLink: payLink) : billingMessage(plan, payLink: payLink));
  final send = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(sheet).bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(group != null ? 'Cobrar ${group.payerFirst} (responsável)' : 'Cobrar ${plan.name.split(' ').first}',
                style: CF.body(22, weight: FontWeight.w700)),
            Text('Confira a mensagem. Nada é enviado sem você tocar em enviar no WhatsApp.',
                style: CF.body(15, color: CF.muted)),
            const SizedBox(height: 14),
            TextField(controller: controller, minLines: 8, maxLines: 14, style: CF.body(16)),
            if (BillingStore.instance.pixKey.isEmpty) ...[
              const SizedBox(height: 8),
              Text('Dica: cadastre sua chave Pix em Mais › Configurações para ela aparecer aqui.',
                  style: CF.body(14, color: CF.muted)),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: CF.whatsapp),
              onPressed: () => Navigator.pop(sheet, 'msg'),
              icon: const Icon(Icons.chat_rounded, size: 18),
              label: const Text('Abrir no WhatsApp'),
            ),
            if (payLink != null) ...[
              const SizedBox(height: 8),
              Text('O link abre uma página com o valor, o QR Code e o botão "Copiar código Pix". '
                  '(O WhatsApp não entrega mensagens com o código direto.)',
                  style: CF.body(13, color: CF.muted, height: 1.3)),
            ],
          ]),
        ),
      ),
    ),
  );
  final text = controller.text;
  controller.dispose();
  if (send == null) return;
  var phone = (group?.payerPhone ?? plan.phone).replaceAll(RegExp(r'[^0-9]'), '');
  if (phone.length == 10 || phone.length == 11) phone = '55$phone';
  final url = whatsAppLink(phone, text: text);
  final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Não foi possível abrir o WhatsApp neste aparelho.')),
    );
  }
}

// ---------------------------------------------------------------------------
// Pix com valor
// ---------------------------------------------------------------------------

/// Mostra o Pix "copia e cola" e o QR Code já com o valor que falta.
Future<void> openPixSheet(BuildContext context, StudentPlan plan) async {
  final store = BillingStore.instance;
  if (store.pixKey.isEmpty) {
    final saved = await openPixSettings(context);
    if (saved != true || !context.mounted) return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => AnimatedBuilder(
      animation: store,
      builder: (sheet, _) {
        final group = store.groupFor(plan);
        final left = group != null ? store.groupRemaining(group) : store.remaining(plan);
        final code = group != null ? store.groupPixCode(group) : store.pixCodeFor(plan);
        final first = group != null ? '${group.payerFirst} (conta da família)' : plan.name.split(' ').first;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Pix de $first', style: CF.body(22, weight: FontWeight.w700)),
                Text(
                  left > 0
                      ? '${money(left)} de ${monthNames[store.selectedMonth.month - 1]}. '
                          'O valor já vai preenchido no app do banco.'
                      : 'Nada em aberto neste mês. O Pix vai sem valor; quem paga digita.',
                  style: CF.body(15, color: CF.muted, height: 1.35),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: CF.line),
                    ),
                    child: QrImageView(data: code, size: 210, backgroundColor: Colors.white),
                  ),
                ),
                const SizedBox(height: 8),
                Text('Mostre este código para pagar na hora, pelo celular.',
                    textAlign: TextAlign.center, style: CF.body(13.5, color: CF.muted)),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: CF.greyBg, borderRadius: BorderRadius.circular(12)),
                  child: SelectableText(code, style: CF.body(13, color: CF.text)),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (sheet.mounted) {
                      ScaffoldMessenger.of(sheet).showSnackBar(
                        const SnackBar(content: Text('Código Pix copiado. É só colar na conversa.')),
                      );
                    }
                  },
                  style: FilledButton.styleFrom(backgroundColor: CF.pix),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copiar Pix copia e cola'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheet);
                    openWhatsAppBilling(context, plan);
                  },
                  icon: const Icon(Icons.chat_rounded, size: 18),
                  label: const Text('Mandar cobrança com link de pagamento'),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => openPixSettings(sheet),
                  child: Text('Chave: ${store.pixFor(plan).key}${store.hasSecondPix ? ' (${store.pixFor(plan).label})' : ''} · alterar'),
                ),
              ]),
            ),
          ),
        );
      },
    ),
  );
}

/// Pede chave, nome e cidade do Pix. Retorna `true` se salvou.
Future<bool?> openPixSettings(BuildContext context) {
  final store = BillingStore.instance;
  final key = TextEditingController(text: store.pixKey);
  final name = TextEditingController(text: store.pixName.isNotEmpty ? store.pixName : store.businessName);
  final city = TextEditingController(text: store.pixCity);
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Dados do seu Pix'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: key,
            decoration: const InputDecoration(
              labelText: 'Chave Pix',
              helperText: 'CPF, CNPJ, e-mail, celular com DDD ou chave aleatória',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Seu nome (aparece para quem paga)'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: city,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Cidade'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (key.text.trim().isEmpty) return;
            store.setPixInfo(key: key.text, name: name.text, city: city.text);
            Navigator.pop(ctx, true);
          },
          child: const Text('Salvar'),
        ),
      ],
    ),
  );
}


/// Segunda chave Pix (ex.: CNPJ e pessoal). Retorna `true` se salvou.
Future<bool?> openSecondPixSettings(BuildContext context) {
  final store = BillingStore.instance;
  final label1 = TextEditingController(text: store.pixLabel);
  final key = TextEditingController(text: store.pixKey2);
  final name = TextEditingController(text: store.pixName2);
  final label2 = TextEditingController(text: store.pixLabel2);
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Segunda chave Pix'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Para quem recebe em duas contas, por exemplo uma no CNPJ e outra no pessoal. '
              'Na ficha de cada cliente você escolhe em qual ele paga.',
              style: CF.body(14, color: CF.muted, height: 1.35)),
          const SizedBox(height: 12),
          TextField(
            controller: label1,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Apelido da chave principal',
              hintText: 'Ex.: CNPJ',
              helperText: 'Chave principal: ${store.pixKey.isEmpty ? 'ainda não cadastrada' : store.pixKey}',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: key,
            decoration: const InputDecoration(
              labelText: 'Segunda chave Pix',
              helperText: 'CPF, CNPJ, e-mail, celular com DDD ou chave aleatória',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: label2,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Apelido da segunda chave', hintText: 'Ex.: Pessoal'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nome do titular desta chave',
              helperText: 'Deixe vazio para usar o mesmo da chave principal',
            ),
          ),
        ]),
      ),
      actions: [
        if (store.hasSecondPix)
          TextButton(
            onPressed: () {
              store.setSecondPix(label1: label1.text, key: '', name: '', label2: '');
              Navigator.pop(ctx, true);
            },
            style: TextButton.styleFrom(foregroundColor: CF.red),
            child: const Text('Remover'),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (key.text.trim().isEmpty) return;
            store.setSecondPix(label1: label1.text, key: key.text, name: name.text, label2: label2.text);
            Navigator.pop(ctx, true);
          },
          child: const Text('Salvar'),
        ),
      ],
    ),
  );
}


// ---------------------------------------------------------------------------
// Fila de cobrança: abre o WhatsApp de cada pessoa, uma depois da outra
// ---------------------------------------------------------------------------

class _QueueItem {
  _QueueItem(this.plan, this.group, this.amount, this.phone, this.overdue);
  final StudentPlan plan;
  final PayGroup? group;
  final double amount;
  final String phone;
  final bool overdue;
  String get key => group != null ? 'g:${group!.members.first.id}' : plan.id;
  String get name => group?.payerFirst ?? plan.name.split(' ').first;
}

String _qDigits(String v) => v.replaceAll(RegExp(r'[^0-9]'), '');

/// Quem tem valor a receber e WhatsApp cadastrado. Uma pessoa por conta (responsável financeiro junta todos).
List<_QueueItem> _chargeQueue({bool withoutPhone = false}) {
  final store = BillingStore.instance;
  final seen = <String>{};
  final out = <_QueueItem>[];
  for (final p in store.activePlans) {
    final g = store.groupFor(p);
    final key = g != null ? 'g:${g.members.first.id}' : p.id;
    if (!seen.add(key)) continue;
    final amount = g != null ? store.groupRemaining(g) : store.remaining(p);
    if (amount <= 0.009) continue;
    final phone = _qDigits(g?.payerPhone ?? p.phone);
    final hasPhone = phone.length >= 10;
    if (hasPhone == withoutPhone) continue;
    final st = store.status(g?.members.first ?? p);
    out.add(_QueueItem(p, g, amount, phone, st == BillStatus.overdue));
  }
  out.sort((a, b) => (a.overdue ? 0 : 1).compareTo(b.overdue ? 0 : 1));
  return out;
}

Future<bool> _openQueueItem(_QueueItem it) async {
  final store = BillingStore.instance;
  final g = it.group;
  final first = g?.members.first ?? it.plan;
  final payLink = await PayLinks.linkFor(
    clientId: first.id,
    payerFirst: g?.payerFirst ?? it.plan.name.split(' ').first,
    amount: it.amount,
    due: g != null ? store.groupDue(g) : store.dueDate(it.plan),
    pixKey: store.pixFor(first).key,
    pixCode: g != null ? store.groupPixCode(g) : store.pixCodeFor(it.plan),
  );
  final text = g != null ? groupBillingMessage(g, payLink: payLink) : billingMessage(it.plan, payLink: payLink);
  var phone = it.phone;
  if (phone.length == 10 || phone.length == 11) phone = '55$phone';
  return launchUrl(whatsAppLink(phone, text: text), mode: LaunchMode.externalApplication);
}

Future<void> showChargeQueue(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _ChargeQueueSheet(),
    );

class _ChargeQueueSheet extends StatefulWidget {
  const _ChargeQueueSheet();
  @override
  State<_ChargeQueueSheet> createState() => _ChargeQueueSheetState();
}

class _ChargeQueueSheetState extends State<_ChargeQueueSheet> {
  /// Andamento por mês, enquanto o app está aberto: chave da pessoa -> 'sent' ou 'skip'.
  static final Map<String, Map<String, String>> _progress = {};

  late final List<_QueueItem> items = _chargeQueue();
  final noPhone = _chargeQueue(withoutPhone: true);
  bool busy = false;

  String get _month {
    final m = BillingStore.instance.selectedMonth;
    return '${m.year}-${m.month}';
  }

  Map<String, String> get done => _progress.putIfAbsent(_month, () => {});

  _QueueItem? get next {
    for (final it in items) {
      if (!done.containsKey(it.key)) return it;
    }
    return null;
  }

  Future<void> _open(_QueueItem it) async {
    if (busy) return;
    setState(() => busy = true);
    final ok = await _openQueueItem(it);
    if (!mounted) return;
    setState(() {
      busy = false;
      if (ok) done[it.key] = 'sent';
    });
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o WhatsApp neste aparelho.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final handled = items.where((i) => done.containsKey(i.key)).length;
    final n = next;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Cobrar todos', style: CF.body(22, weight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              'Toque no botão: o WhatsApp abre com a mensagem pronta de cada pessoa. '
              'Você só toca em enviar e volta aqui. Nada é enviado sem você.',
              style: CF.body(14.5, color: CF.muted, height: 1.3),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: items.isEmpty ? 0 : handled / items.length, minHeight: 8),
            ),
            const SizedBox(height: 4),
            Text('$handled de ${items.length}', style: CF.body(13, color: CF.muted)),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final it in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      done[it.key] == 'sent'
                          ? Icons.check_circle_rounded
                          : done[it.key] == 'skip'
                              ? Icons.remove_circle_outline_rounded
                              : Icons.radio_button_unchecked_rounded,
                      color: done[it.key] == 'sent' ? CF.green : CF.muted,
                    ),
                    title: Text(it.name, style: CF.body(16, weight: FontWeight.w700)),
                    subtitle: Text(
                      '${money(it.amount)}${it.overdue ? ' · em atraso' : ''}'
                      '${done[it.key] == 'sent' ? ' · aberto no WhatsApp' : done[it.key] == 'skip' ? ' · pulado' : ''}',
                      style: CF.body(13.5, color: it.overdue && !done.containsKey(it.key) ? CF.red : CF.muted),
                    ),
                    trailing: Wrap(spacing: 0, children: [
                      if (!done.containsKey(it.key))
                        TextButton(onPressed: busy ? null : () => setState(() => done[it.key] = 'skip'), child: const Text('Pular')),
                      TextButton(
                        onPressed: busy ? null : () => _open(it),
                        child: Text(done[it.key] == 'sent' ? 'Abrir de novo' : 'Abrir'),
                      ),
                    ]),
                  ),
                if (noPhone.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Sem WhatsApp cadastrado (não entram na fila): ${noPhone.map((e) => e.name).join(', ')}.',
                      style: CF.body(13, color: CF.muted, height: 1.3),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            if (n != null)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: CF.whatsapp, minimumSize: const Size(0, 48)),
                onPressed: busy ? null : () => _open(n),
                icon: busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.chat_rounded, size: 20),
                label: Text(handled == 0 ? 'Começar: ${n.name}' : 'Próxima cobrança: ${n.name}'),
              )
            else
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Fila concluída!', textAlign: TextAlign.center, style: CF.body(17, weight: FontWeight.w700, color: CF.green)),
                TextButton(onPressed: () => setState(() => done.clear()), child: const Text('Recomeçar a fila')),
              ]),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar')),
          ]),
        ),
      ),
    );
  }
}
