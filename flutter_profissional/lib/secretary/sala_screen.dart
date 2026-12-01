import 'package:flutter/material.dart';

import '../agenda_events.dart';
import '../billing/billing_engine.dart';
import '../billing/billing_store.dart';
import '../billing/pro_gate.dart';
import '../config.dart';
import '../ui/cf_theme.dart';
import '../ui/motion.dart';
import '../ui/widgets.dart';
import 'assistant.dart';
import 'missions.dart';

/// Minhas missões: a sala do assistente, com as missões do dia em cards.
class SalaScreen extends StatelessWidget {
  const SalaScreen({super.key, this.onFinance, this.onAgenda});
  final VoidCallback? onFinance;
  final VoidCallback? onAgenda;

  @override
  Widget build(BuildContext context) {
    final store = BillingStore.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([store, AgendaEvents.instance, SecretaryDay.instance, AssistantPrefs.instance]),
      builder: (context, _) {
        final today = store.today;
        final missions = todaysMissions(context, onFinance: onFinance);
        final done = SecretaryDay.instance.doneCount(today);
        final total = done + missions.length;
        final (pose, words) = assistantMood(missions);
        final who = AssistantPrefs.instance.shown;
        final showLocked = store.isFree && !AppConfig.hidePricing && ProGate.openPlans != null;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Cabeçalho: o assistente escolhido e o progresso do dia.
          Container(
            padding: const EdgeInsets.fromLTRB(12, 16, 18, 18),
            decoration: BoxDecoration(
              color: CF.ink,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              AssistantAvatar(who: who, pose: pose, size: 104),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Minhas missões', style: CF.body(26, weight: FontWeight.w700, color: Colors.white)),
                  Text('com ${who.article} ${who.name}, ${who.role.toLowerCase()}',
                      style: CF.body(14, color: Colors.white70)),
                  const SizedBox(height: 4),
                  Text(words, style: CF.body(16, color: CF.lap, weight: FontWeight.w600)),
                  const SizedBox(height: 14),
                  Text(
                    total == 0 ? 'Nenhuma missão hoje.' : '$done de $total ${total == 1 ? 'missão feita' : 'missões feitas'} hoje',
                    style: CF.body(14, color: Colors.white70),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: total == 0 ? 1 : done / total),
                      duration: motion(context, 600),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => LinearProgressIndicator(
                        value: v,
                        minHeight: 10,
                        backgroundColor: Colors.white.withValues(alpha: .14),
                        valueColor: const AlwaysStoppedAnimation(CF.lap),
                      ),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          const _TodayAgenda(),
          if (missions.isEmpty)
            Panel(
              child: EmptyNote(
                icon: Icons.task_alt_rounded,
                text: done > 0
                    ? 'Missões do dia cumpridas. Bom trabalho!'
                    : 'Nada pendente agora. ${who.article == 'a' ? 'A' : 'O'} ${who.name} avisa quando surgir algo.',
              ),
            ),
          for (var i = 0; i < missions.length; i++)
            FadeInUp(
              key: ValueKey(missions[i].key),
              delayMs: 80 * (i + 1),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _MissionCard(mission: missions[i], today: today),
              ),
            ),
          if (showLocked) ...[
            const SizedBox(height: 4),
            const _LockedMission(),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => openAssistantChoice(context),
              icon: const Icon(Icons.swap_horiz_rounded),
              label: Text(AssistantPrefs.instance.who == null ? 'Escolher meu assistente' : 'Trocar de assistente'),
            ),
          ),
          Text(
            'As missões feitas e as deixadas para amanhã saem da lista até o fim do dia.',
            style: CF.body(13.5, color: CF.muted),
          ),
        ]);
      },
    );
  }
}

class _MissionCard extends StatelessWidget {
  const _MissionCard({required this.mission, required this.today});
  final Mission mission;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final m = mission;
    final color = m.urgent ? CF.red : m.group.color;
    void doIt() {
      if (!m.keepOpen) SecretaryDay.instance.markDone(m.key, today);
      m.onAction?.call();
    }

    return Material(
      color: CF.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: m.urgent ? CF.red.withValues(alpha: .5) : CF.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: m.onOpen,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 6, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    IconBadge(m.icon, color: color, size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(m.urgent ? 'URGENTE · ${m.group.label.toUpperCase()}' : m.group.label.toUpperCase(),
                            style: CF.body(12, color: color, weight: FontWeight.w800)),
                        Text(m.title, style: CF.body(17, weight: FontWeight.w700)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(m.detail, style: CF.body(14.5, color: CF.muted, height: 1.3)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (m.actionLabel != null)
                      FilledButton(
                        onPressed: doIt,
                        style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size(0, 40)),
                        child: Text(m.actionLabel!),
                      ),
                    if (!m.urgent)
                      TextButton(
                        onPressed: () => SecretaryDay.instance.later(m.key, today),
                        child: const Text('Deixar para amanhã'),
                      ),
                  ]),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// No Agenda Grátis: as missões de dinheiro aparecem trancadas, como convite.
class _LockedMission extends StatelessWidget {
  const _LockedMission();

  @override
  Widget build(BuildContext context) => Material(
        color: CF.greyBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: CF.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: ProGate.openPlans,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const IconBadge(Icons.lock_rounded, color: CF.grey, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Missões de dinheiro', style: CF.body(17, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('Assine o Essencial para eu lembrar quem cobrar, quando cobrar e as suas contas a pagar.',
                      style: CF.body(14.5, color: CF.muted, height: 1.3)),
                ]),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: ProGate.openPlans, child: const Text('Ver planos')),
            ]),
          ),
        ),
      );
}

/// "Sua agenda de hoje": os atendimentos do dia, com os que já terminaram riscados.
class _TodayAgenda extends StatelessWidget {
  const _TodayAgenda();

  @override
  Widget build(BuildContext context) {
    final store = BillingStore.instance;
    final t = store.terms;
    final today = store.today;
    final now = DateTime.now();
    final items = [
      for (final (p, line) in store.sessionsOn(today))
        if (store.happens(line.outcome)) (p, line),
    ]..sort((a, b) => (a.$2.time.isEmpty ? '99' : a.$2.time).compareTo(b.$2.time.isEmpty ? '99' : b.$2.time));
    if (items.isEmpty) return const SizedBox.shrink();
    final day = todaySessions(now);
    bool over((StudentPlan, LessonLine) e) {
      final parts = e.$2.time.split(':');
      final h = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
      if (h == null) return false;
      final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      final end = DateTime(today.year, today.month, today.day, h, m).add(Duration(minutes: e.$1.durationMinutes));
      return !end.isAfter(now);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Panel(
        icon: Icons.today_rounded,
        color: CF.blue,
        title: 'Sua agenda de hoje',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            day.left == 0
                ? 'Atendimentos de hoje concluídos.'
                : day.left == day.total
                    ? 'Hoje são ${t.count(day.total)}.'
                    : 'Faltam ${t.count(day.left)} de ${day.total}.',
            style: CF.body(14.5, color: CF.muted, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          for (final e in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Icon(over(e) ? Icons.check_circle_rounded : Icons.schedule_rounded,
                    size: 20, color: over(e) ? CF.green : CF.blue),
                const SizedBox(width: 10),
                SizedBox(
                  width: 52,
                  child: Text(e.$2.time.isEmpty ? '--:--' : e.$2.time,
                      style: CF.body(15, weight: FontWeight.w700, color: over(e) ? CF.muted : CF.ink)),
                ),
                Expanded(
                  child: Text(
                    e.$1.name,
                    overflow: TextOverflow.ellipsis,
                    style: CF.body(15, color: over(e) ? CF.muted : CF.ink).copyWith(
                      decoration: over(e) ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}
