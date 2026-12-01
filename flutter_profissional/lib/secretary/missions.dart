import 'package:flutter/material.dart';

import '../billing/billing_engine.dart';
import '../billing/billing_screen.dart';
import '../billing/billing_store.dart';
import '../ui/cf_theme.dart';
import '../ui/confirmations.dart';

/// Grupos de missão: cada um tem uma cor na sala da Léa.
enum MissionGroup { dinheiro, agenda, clientes, contas }

extension MissionGroupLook on MissionGroup {
  String get label => switch (this) {
        MissionGroup.dinheiro => 'Dinheiro',
        MissionGroup.agenda => 'Agenda',
        MissionGroup.clientes => 'Clientes',
        MissionGroup.contas => 'Suas contas',
      };
  Color get color => switch (this) {
        MissionGroup.dinheiro => CF.green,
        MissionGroup.agenda => CF.blue,
        MissionGroup.clientes => CF.violet,
        MissionGroup.contas => CF.amber,
      };
}

/// Uma tarefa que a Léa pede para o profissional, com o botão que resolve.
class Mission {
  const Mission({
    required this.key,
    required this.group,
    required this.priority,
    required this.icon,
    required this.title,
    required this.detail,
    required this.onOpen,
    this.actionLabel,
    this.onAction,
    this.urgent = false,
    this.keepOpen = false,
  });

  /// Identifica a missão no dia (para "feita" e "deixar para amanhã").
  final String key;
  final MissionGroup group;

  /// 0 é o mais urgente.
  final int priority;
  final IconData icon;
  final String title, detail;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onOpen;

  /// Dinheiro atrasado: não pode ser deixado para amanhã.
  final bool urgent;

  /// O botão não encerra a missão: ela some sozinha quando o trabalho termina
  /// (ex.: confirmar as aulas do dia, uma por uma).
  final bool keepOpen;
}

/// O que a Léa lembra do dia: missões feitas e deixadas para amanhã.
/// Fica na memória enquanto o app está aberto.
class SecretaryDay extends ChangeNotifier {
  SecretaryDay._();
  static final SecretaryDay instance = SecretaryDay._();

  String _day = '';
  final Set<String> _done = {};
  final Set<String> _later = {};

  void _roll(DateTime today) {
    final d = '${today.year}-${today.month}-${today.day}';
    if (d != _day) {
      _day = d;
      _done.clear();
      _later.clear();
    }
  }

  int doneCount(DateTime today) {
    _roll(today);
    return _done.length;
  }

  bool hidden(String key, DateTime today) {
    _roll(today);
    return _done.contains(key) || _later.contains(key);
  }

  void markDone(String key, DateTime today) {
    _roll(today);
    if (_done.add(key)) notifyListeners();
  }

  void later(String key, DateTime today) {
    _roll(today);
    if (_later.add(key)) notifyListeners();
  }
}

int _minutes(String hhmm) {
  final parts = hhmm.split(':');
  if (parts.length != 2) return 24 * 60;
  return (int.tryParse(parts[0]) ?? 24) * 60 + (int.tryParse(parts[1]) ?? 0);
}

/// As missões de hoje, da mais urgente para a menos urgente.
/// No Agenda Grátis só entram as da agenda.
List<Mission> todaysMissions(BuildContext context, {VoidCallback? onFinance}) {
  final store = BillingStore.instance;
  final day = SecretaryDay.instance;
  final t = store.terms;
  final today = store.today;
  final current = DateTime(today.year, today.month);
  final monthKey = '${current.year}-${current.month}';
  final nowMin = DateTime.now().hour * 60 + DateTime.now().minute;
  final out = <Mission>[];
  void add(Mission m) {
    if (!day.hidden(m.key, today)) out.add(m);
  }

  // Confirmar pelo WhatsApp os atendimentos de hoje que ainda vão acontecer (Profissional).
  if (store.isPro) {
    final toConfirm = [
      for (final e in store.sessionsOn(today))
        if (Confirmations.canConfirmOn(e.$1, e.$2, today) &&
            !Confirmations.instance.sent(e.$1.id, e.$2.date) &&
            (e.$2.time.isEmpty || _minutes(e.$2.time) > nowMin))
          e,
    ];
    if (toConfirm.isNotEmpty) {
      add(Mission(
        key: 'confirmar-hoje:${dateOnly(today)}',
        group: MissionGroup.agenda,
        priority: 2,
        icon: Icons.chat_rounded,
        title: 'Confirmar ${t.count(toConfirm.length)} de hoje',
        detail: 'Uma mensagem pelo WhatsApp para cada cliente, pronta para enviar.',
        actionLabel: 'Confirmar',
        keepOpen: true,
        onAction: () => showConfirmQueue(context, toConfirm),
        onOpen: () => showConfirmQueue(context, toConfirm),
      ));
    }
  }

  // Atendimentos de hoje que já passaram e não foram marcados.
  for (final (p, line) in store.sessionsOn(today)) {
    final pending = line.record == null || (line.isExtra && line.record?.status == LessonStatus.scheduled);
    if (line.outcome == LessonOutcome.charged && pending && line.time.isNotEmpty && _minutes(line.time) < nowMin) {
      add(Mission(
        key: 'confirm:${p.id}:${dateOnly(line.date)}:${line.time}',
        group: MissionGroup.agenda,
        priority: 1,
        icon: Icons.fact_check_rounded,
        title: 'Marque ${t.theSession} das ${line.time}',
        detail: '${p.name} veio? Marque como ${t.g('realizada', 'realizado')} ou registre a falta.',
        actionLabel: t.g('Realizada', 'Realizado'),
        onAction: () => store.saveLesson(
            p.id, line.date, LessonRecord(status: LessonStatus.completed, extra: line.isExtra, time: line.record?.time)),
        onOpen: () => openLessonEditor(context, p, line),
      ));
    }
  }

  if (!store.isFree) {
    for (final p in store.activePlans) {
      final st = store.status(p, month: current);
      final left = store.remaining(p, month: current);
      if (st == BillStatus.overdue) {
        add(Mission(
          key: 'overdue:${p.id}:$monthKey',
          group: MissionGroup.dinheiro,
          priority: 0,
          urgent: true,
          icon: Icons.error_rounded,
          title: 'Cobrar ${p.name}',
          detail: 'Pagamento atrasado. Falta ${money(left)}, venceu em ${ddmm(store.dueDate(p, month: current))}.',
          actionLabel: 'Cobrar',
          onAction: () => openWhatsAppBilling(context, p),
          onOpen: () => openBillDetail(context, p),
        ));
      } else if (st == BillStatus.pending || st == BillStatus.partial) {
        final days = store.dueDate(p, month: current).difference(today).inDays;
        if (days >= 0 && days <= 3) {
          add(Mission(
            key: 'due:${p.id}:$monthKey',
            group: MissionGroup.dinheiro,
            priority: 2,
            icon: Icons.schedule_rounded,
            title: days == 0 ? 'Vence hoje: ${p.name}' : '${p.name} vence em $days dia${days == 1 ? '' : 's'}',
            detail: '${money(left)} a receber. Um lembrete gentil ajuda.',
            actionLabel: 'Lembrar',
            onAction: () => openWhatsAppBilling(context, p),
            onOpen: () => openBillDetail(context, p),
          ));
        }
      }
      if (p.model == BillingModel.package) {
        final b = store.bill(p, month: current);
        if (b.packageRemaining <= 2) {
          add(Mission(
            key: 'package:${p.id}:$monthKey:${b.packageRemaining}',
            group: MissionGroup.clientes,
            priority: 3,
            icon: Icons.inventory_2_rounded,
            title: 'Pacote de ${p.name} está acabando',
            detail: b.packageRemaining == 0
                ? 'Não sobrou nenhum${t.g('a', '')} ${t.session}. Combine a renovação.'
                : 'Restam ${t.count(b.packageRemaining)}. Combine a renovação.',
            actionLabel: 'Ver conta',
            onAction: () => openBillDetail(context, p),
            onOpen: () => openBillDetail(context, p),
          ));
        }
      }
    }

    // Contas do profissional atrasadas ou vencendo nos próximos dias.
    for (final e in store.billsDue()) {
      final overdue = dateOnly(e.date).isBefore(today);
      final isToday = dateOnly(e.date) == today;
      add(Mission(
        key: 'bill:${e.id}:${dateOnly(e.date)}',
        group: MissionGroup.contas,
        priority: overdue ? 0 : 2,
        urgent: overdue,
        icon: Icons.receipt_long_rounded,
        title: overdue
            ? 'Conta atrasada: ${e.description}'
            : (isToday ? 'Conta vence hoje: ${e.description}' : 'Conta vence em ${ddmm(e.date)}: ${e.description}'),
        detail: '${money(e.amount)}${e.fixed ? ' · despesa fixa' : ''}. Já pagou? Dê baixa.',
        actionLabel: 'Dar baixa',
        onAction: () => store.payExpense(e),
        onOpen: onFinance ?? () {},
      ));
    }
  }

  // Mais urgente primeiro; na mesma urgência, a ordem em que apareceram.
  final order = List<int>.generate(out.length, (i) => i)
    ..sort((a, b) {
      final c = out[a].priority.compareTo(out[b].priority);
      return c != 0 ? c : a.compareTo(b);
    });
  return [for (final i in order) out[i]];
}
