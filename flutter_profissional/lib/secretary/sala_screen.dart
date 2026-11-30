import 'package:flutter/material.dart';

import '../agenda_events.dart';
import '../billing/billing_store.dart';
import '../billing/pro_gate.dart';
import '../config.dart';
import '../ui/cf_theme.dart';
import '../ui/motion.dart';
import '../ui/widgets.dart';
import 'lea.dart';
import 'missions.dart';

/// O que a Léa diz, conforme o dia.
(LeaPose, String) leaMood(List<Mission> missions) {
  final urgent = missions.where((m) => m.urgent).length;
  if (urgent > 0) {
    return (LeaPose.wave, urgent == 1 ? 'Tenho 1 coisa urgente para você' : 'Tenho $urgent coisas urgentes para você');
  }
  if (missions.isNotEmpty) {
    return (LeaPose.clipboard, missions.length == 1 ? '1 missão hoje. Vamos?' : '${missions.length} missões hoje. Vamos?');
  }
  return (LeaPose.coffee, 'Tudo em dia por aqui!');
}

/// Card da Léa na tela inicial: ela acena e chama para a sala.
class LeaCard extends StatelessWidget {
  const LeaCard({super.key, required this.onOpen, this.onFinance});
  final VoidCallback onOpen;
  final VoidCallback? onFinance;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: SecretaryDay.instance,
      builder: (context, _) {
        final missions = todaysMissions(context, onFinance: onFinance);
        final (pose, words) = leaMood(missions);
        return Material(
          color: CF.amberBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: const BorderSide(color: CF.lap, width: 1.5),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 16, 14),
              child: Row(children: [
                LeaAvatar(pose: pose, size: 96),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Léa, sua secretária', style: CF.body(13.5, color: CF.amber, weight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: CF.surface,
                        borderRadius: const BorderRadius.only(
                          topRight: Radius.circular(16),
                          bottomLeft: Radius.circular(16),
                          bottomRight: Radius.circular(16),
                          topLeft: Radius.circular(4),
                        ),
                        border: Border.all(color: CF.line),
                      ),
                      child: Text(words, style: CF.body(16.5, weight: FontWeight.w700, height: 1.25)),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: onOpen,
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Entrar na sala')),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Sala da Léa: as missões do dia em cards.
class SalaScreen extends StatelessWidget {
  const SalaScreen({super.key, this.onFinance, this.onAgenda});
  final VoidCallback? onFinance;
  final VoidCallback? onAgenda;

  @override
  Widget build(BuildContext context) {
    final store = BillingStore.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([store, AgendaEvents.instance, SecretaryDay.instance]),
      builder: (context, _) {
        final today = store.today;
        final missions = todaysMissions(context, onFinance: onFinance);
        final done = SecretaryDay.instance.doneCount(today);
        final total = done + missions.length;
        final (pose, words) = leaMood(missions);
        final showLocked = store.isFree && !AppConfig.hidePricing && ProGate.openPlans != null;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Cabeçalho: a Léa e o progresso do dia.
          Container(
            padding: const EdgeInsets.fromLTRB(12, 16, 18, 18),
            decoration: BoxDecoration(
              color: CF.ink,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              LeaAvatar(pose: pose, size: 104),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Sala da Léa', style: CF.body(26, weight: FontWeight.w700, color: Colors.white)),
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
          if (missions.isEmpty)
            Panel(
              child: EmptyNote(
                icon: Icons.task_alt_rounded,
                text: done > 0 ? 'Missões do dia cumpridas. Bom trabalho!' : 'Nada pendente agora. A Léa avisa quando surgir algo.',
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
      SecretaryDay.instance.markDone(m.key, today);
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
                  Text('Assine o Essencial e eu lembro quem cobrar, quando cobrar e as suas contas a pagar.',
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
