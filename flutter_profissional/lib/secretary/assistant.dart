import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../billing/billing_store.dart';
import '../ui/cf_theme.dart';
import '../ui/motion.dart';
import 'missions.dart';

/// Os dois assistentes oficiais do Léguno. Mesmas funções; muda só o personagem.
enum AssistantWho { lea, leo }

extension AssistantWhoInfo on AssistantWho {
  String get name => this == AssistantWho.lea ? 'Léa' : 'Léo';
  String get role => this == AssistantWho.lea ? 'Sua secretária virtual' : 'Seu secretário virtual';
  String get article => this == AssistantWho.lea ? 'a' : 'o';
  String get welcome => this == AssistantWho.lea
      ? 'Olá! Eu sou a Léa, sua nova secretária virtual. Vamos organizar sua rotina?'
      : 'Olá! Eu sou o Léo, seu novo secretário virtual. Vamos organizar sua rotina?';
}

/// As três posições oficiais de cada personagem.
enum AssistantPose {
  /// Recepção: acenando. Boas-vindas e saudações.
  recepcao,

  /// Atenção e missões: apontando, piscando. Tarefas e pendências.
  missoes,

  /// Organização e reflexão: mão no queixo. Agenda vazia, oportunidades.
  reflexao,
}

String assistantAsset(AssistantWho who, AssistantPose pose) =>
    'assets/assistente/${who == AssistantWho.lea ? 'lea' : 'leo'}_${pose.name}.png';

/// Preferências do assistente, gravadas na conta (tabela `cf_assistant_prefs`),
/// para valerem em todos os aparelhos. Sem internet ou sem conta (demonstração),
/// tudo continua funcionando só na memória.
class AssistantPrefs extends ChangeNotifier {
  AssistantPrefs._();
  static final AssistantPrefs instance = AssistantPrefs._();

  AssistantWho? _who;
  bool _later = false;
  bool _minimized = false;
  bool _askedThisSession = false;
  bool loaded = false;

  bool enabled = true;
  bool animations = true;
  bool motivational = true;
  bool financeAlerts = true;
  bool agendaReminders = true;

  /// 'sempre', 'normal' ou 'pouco'.
  String frequency = 'normal';
  String? lastMessageKey;

  /// Mensagens já mostradas nesta abertura do app (continuam visíveis até fechar).
  final Set<String> _shownNow = {};
  bool shownNow(String key) => _shownNow.contains(key);

  AssistantWho? get who => _who;

  /// Enquanto ninguém foi escolhido, a Léa aparece como padrão.
  AssistantWho get shown => _who ?? AssistantWho.lea;
  bool get askedLater => _later;
  bool get minimized => _minimized;

  /// A escolha salva já foi lida (ou não há conta: demonstração, só na memória).
  bool get ready => loaded || _uid == null;

  /// Pergunta só uma vez na vida da conta: quem já escolheu ou pediu "mais tarde"
  /// não vê de novo. Espera a escolha salva chegar do banco antes de decidir,
  /// senão perguntaria de novo a cada vez que o app abre.
  bool get shouldAsk => ready && _who == null && !_later && !_askedThisSession;

  SupabaseClient? get _db {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  String? get _uid => _db?.auth.currentUser?.id;

  Future<void> load() async {
    final db = _db;
    final uid = _uid;
    if (db == null || uid == null) return;
    try {
      final rows = await db.from('cf_assistant_prefs').select().eq('owner_id', uid);
      if (rows.isNotEmpty) {
        final r = rows.first;
        final a = r['assistant'] as String?;
        _who = a == 'leo' ? AssistantWho.leo : (a == 'lea' ? AssistantWho.lea : null);
        _later = r['chose_later'] as bool? ?? false;
        enabled = r['enabled'] as bool? ?? true;
        animations = r['animations'] as bool? ?? true;
        motivational = r['motivational'] as bool? ?? true;
        financeAlerts = r['finance_alerts'] as bool? ?? true;
        agendaReminders = r['agenda_reminders'] as bool? ?? true;
        frequency = r['frequency'] as String? ?? 'normal';
        _minimized = r['minimized'] as bool? ?? false;
        lastMessageKey = r['last_message_key'] as String?;
      }
      loaded = true;
      notifyListeners();
    } catch (e) {
      debugPrint('Léguno: preferências do assistente indisponíveis ($e)');
    }
  }

  void clear() {
    _who = null;
    _later = false;
    _minimized = false;
    _askedThisSession = false;
    loaded = false;
    enabled = animations = motivational = financeAlerts = agendaReminders = true;
    frequency = 'normal';
    lastMessageKey = null;
    _shownNow.clear();
    notifyListeners();
  }

  Future<void> _save([Map<String, Object?> extra = const {}]) async {
    final db = _db;
    final uid = _uid;
    if (db == null || uid == null) return;
    try {
      await db.from('cf_assistant_prefs').upsert({
        'owner_id': uid,
        'assistant': _who == null ? null : (_who == AssistantWho.lea ? 'lea' : 'leo'),
        'chose_later': _later,
        'enabled': enabled,
        'animations': animations,
        'motivational': motivational,
        'finance_alerts': financeAlerts,
        'agenda_reminders': agendaReminders,
        'frequency': frequency,
        'minimized': _minimized,
        ...extra,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'owner_id');
    } catch (e) {
      debugPrint('Léguno: não foi possível guardar as preferências do assistente ($e)');
    }
  }

  void markAsked() => _askedThisSession = true;

  void choose(AssistantWho w) {
    _who = w;
    _askedThisSession = true;
    enabled = true;
    notifyListeners();
    unawaited(_save());
  }

  void chooseLater() {
    _later = true;
    _askedThisSession = true;
    notifyListeners();
    unawaited(_save());
  }

  void setMinimized(bool v) {
    if (v == _minimized) return;
    _minimized = v;
    notifyListeners();
    unawaited(_save());
  }

  void update({bool? enabled, bool? animations, bool? motivational, bool? financeAlerts, bool? agendaReminders, String? frequency}) {
    if (enabled != null) this.enabled = enabled;
    if (animations != null) this.animations = animations;
    if (motivational != null) this.motivational = motivational;
    if (financeAlerts != null) this.financeAlerts = financeAlerts;
    if (agendaReminders != null) this.agendaReminders = agendaReminders;
    if (frequency != null) this.frequency = frequency;
    notifyListeners();
    unawaited(_save());
  }

  /// Anota a última mensagem mostrada, para não repetir a mesma saudação o dia todo.
  void rememberMessage(String key) {
    _shownNow.add(key);
    if (key == lastMessageKey) return;
    lastMessageKey = key;
    unawaited(_save({'last_message_key': key, 'last_message_at': DateTime.now().toUtc().toIso8601String()}));
  }

  /// As missões que o assistente comenta, conforme os alertas ligados.
  List<Mission> filter(List<Mission> all) => [
        for (final m in all)
          if ((financeAlerts || (m.group != MissionGroup.dinheiro && m.group != MissionGroup.contas)) &&
              (agendaReminders || m.group != MissionGroup.agenda))
            m,
      ];
}

/// Atendimentos de hoje: quantos são e quantos ainda faltam (os que ainda não
/// terminaram pelo relógio). Muda ao longo do dia: 4 aulas, depois faltam 3...
({int total, int left}) todaySessions([DateTime? now]) {
  final store = BillingStore.instance;
  final at = now ?? DateTime.now();
  final today = store.today;
  var total = 0, left = 0;
  for (final (p, line) in store.sessionsOn(today)) {
    if (!store.happens(line.outcome)) continue;
    total++;
    final parts = line.time.split(':');
    final h = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
    final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    if (h == null) {
      left++; // sem horário: conta como pendente até o fim do dia
      continue;
    }
    final end = DateTime(today.year, today.month, today.day, h, m).add(Duration(minutes: p.durationMinutes));
    if (end.isAfter(at)) left++;
  }
  return (total: total, left: left);
}

/// O que o assistente diz agora, montado com os dados reais do dia.
/// A frase acompanha o dia: cada atendimento que termina diminui o "faltam".
(AssistantPose, String) assistantMood(List<Mission> missions, {DateTime? now}) {
  final store = BillingStore.instance;
  final at = now ?? DateTime.now();
  final hello = at.hour < 12 ? 'Bom dia' : (at.hour < 18 ? 'Boa tarde' : 'Boa noite');
  final t = store.terms;
  final day = todaySessions(at);
  // Complemento sobre a agenda, usado junto das outras frases.
  final agenda = day.total == 0
      ? ''
      : day.left == 0
          ? ' Os atendimentos de hoje já terminaram.'
          : day.left == day.total
              ? ' Hoje são ${t.count(day.total)}.'
              : ' Faltam ${t.count(day.left)} de ${day.total} hoje.';
  final overdue = missions.where((m) => m.urgent && m.group == MissionGroup.dinheiro).length;
  final urgent = missions.where((m) => m.urgent).length;
  if (overdue > 0) {
    return (
      AssistantPose.missoes,
      '${overdue == 1 ? 'Chefe, identifiquei 1 pagamento em atraso!' : 'Chefe, identifiquei $overdue pagamentos em atraso!'}$agenda'
    );
  }
  if (urgent > 0) {
    return (AssistantPose.missoes, 'Chefe, temos ${urgent == 1 ? '1 pendência urgente' : '$urgent pendências urgentes'}!$agenda');
  }
  if (missions.isNotEmpty) {
    return (
      AssistantPose.missoes,
      '${missions.length == 1 ? 'Temos 1 missão para concluir hoje!' : 'Temos ${missions.length} missões para concluir hoje!'}$agenda'
    );
  }
  if (day.total == 0) {
    return (AssistantPose.reflexao, 'Seu dia está sem compromissos. Vamos organizar sua agenda?');
  }
  if (day.left == 0) {
    return (AssistantPose.recepcao, 'Atendimentos de hoje concluídos! Bom trabalho, chefe.');
  }
  if (day.left == day.total) {
    return (AssistantPose.recepcao, '$hello, chefe! Você tem ${t.count(day.total)} hoje. Tudo em ordem!');
  }
  return (AssistantPose.recepcao, '$hello, chefe! Faltam ${t.count(day.left)} de ${day.total} hoje. Tudo em ordem!');
}

/// Avatar do assistente, com movimento curto (2,5 s) feito no próprio app.
/// Os quadros animados de verdade (piscar, acenar) virão dos arquivos finais.
class AssistantAvatar extends StatefulWidget {
  const AssistantAvatar({super.key, required this.who, required this.pose, this.size = 96, this.animate = true, this.ring});
  final AssistantWho who;
  final AssistantPose pose;
  final double size;
  final bool animate;
  final Color? ring;

  @override
  State<AssistantAvatar> createState() => _AssistantAvatarState();
}

class _AssistantAvatarState extends State<AssistantAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2500));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.animate && AssistantPrefs.instance.animations && !reduceMotion(context)) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void didUpdateWidget(AssistantAvatar old) {
    super.didUpdateWidget(old);
    if ((old.pose != widget.pose || old.who != widget.who) && widget.animate && AssistantPrefs.instance.animations && !reduceMotion(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: widget.ring ?? CF.lap, width: widget.size > 70 ? 3 : 2),
        boxShadow: [BoxShadow(color: CF.ink.withValues(alpha: .18), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: ClipOval(
        child: Image.asset(
          assistantAsset(widget.who, widget.pose),
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => Icon(Icons.support_agent_rounded, color: CF.blue, size: widget.size * .5),
        ),
      ),
    );
    return Semantics(
      image: true,
      label: '${widget.who.name}, ${widget.who.role.toLowerCase()}',
      child: AnimatedBuilder(
        animation: _c,
        child: image,
        builder: (context, child) {
          final v = _c.value;
          final fade = 1 - v; // o movimento some ao final
          double angle = 0, dy = 0, scale = 1;
          switch (widget.pose) {
            case AssistantPose.recepcao:
              angle = math.sin(v * math.pi * 5) * .06 * fade; // balanço de aceno
              dy = -math.sin(v * math.pi) * 4;
            case AssistantPose.missoes:
              scale = 1 + math.sin(v * math.pi * 4).abs() * .05 * fade; // pulinhos de entusiasmo
              dy = -math.sin(v * math.pi * 4).abs() * 3 * fade;
            case AssistantPose.reflexao:
              angle = math.sin(v * math.pi) * .05; // inclina a cabeça e volta
          }
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(angle: angle, child: Transform.scale(scale: scale, child: child)),
          );
        },
      ),
    );
  }
}

/// Tela "Quem será seu assistente virtual?".
Future<void> openAssistantChoice(BuildContext context) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _AssistantChoiceDialog(),
    );

class _AssistantChoiceDialog extends StatefulWidget {
  const _AssistantChoiceDialog();

  @override
  State<_AssistantChoiceDialog> createState() => _AssistantChoiceDialogState();
}

class _AssistantChoiceDialogState extends State<_AssistantChoiceDialog> {
  AssistantWho? chosen;

  @override
  Widget build(BuildContext context) {
    final c = chosen;
    return Dialog(
      backgroundColor: CF.ink,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: AnimatedSwitcher(
            duration: motion(context, 300),
            child: c == null ? _choice(context) : _welcome(context, c),
          ),
        ),
      ),
    );
  }

  Widget _choice(BuildContext context) {
    return Column(key: const ValueKey('escolha'), mainAxisSize: MainAxisSize.min, children: [
      Text('Quem será seu assistente virtual?',
          textAlign: TextAlign.center, style: CF.body(25, weight: FontWeight.w700, color: Colors.white)),
      const SizedBox(height: 8),
      Text(
        'Escolha quem vai ajudar você a organizar sua agenda, acompanhar suas finanças e cumprir suas missões diárias.',
        textAlign: TextAlign.center,
        style: CF.body(15.5, color: const Color(0xFFC9D6E8), height: 1.35),
      ),
      const SizedBox(height: 20),
      LayoutBuilder(builder: (context, box) {
        final cards = [
          for (final w in AssistantWho.values)
            _ChoiceCard(who: w, onChoose: () {
              AssistantPrefs.instance.choose(w);
              setState(() => chosen = w);
            }),
        ];
        if (box.maxWidth < 440) {
          return Column(children: [cards[0], const SizedBox(height: 12), cards[1]]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: cards[0]),
          const SizedBox(width: 12),
          Expanded(child: cards[1]),
        ]);
      }),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () {
          AssistantPrefs.instance.chooseLater();
          Navigator.pop(context);
        },
        // O tema dá aos botões um fundo claro em relevo; aqui ele fica
        // transparente, só com a borda branca, para o texto aparecer bem.
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: Colors.transparent,
          side: const BorderSide(color: Color(0xCCFFFFFF), width: 1.5),
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          backgroundBuilder: (context, states, child) => child ?? const SizedBox(),
        ),
        child: const Text('Escolher mais tarde'),
      ),
      Text('Você cuida dos seus clientes. Nós cuidamos da sua organização.',
          textAlign: TextAlign.center, style: CF.body(13.5, color: CF.lap, weight: FontWeight.w600)),
    ]);
  }

  Widget _welcome(BuildContext context, AssistantWho w) {
    return Column(key: const ValueKey('boas-vindas'), mainAxisSize: MainAxisSize.min, children: [
      AssistantAvatar(who: w, pose: AssistantPose.recepcao, size: 150),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Text(w.welcome, textAlign: TextAlign.center, style: CF.body(18, weight: FontWeight.w700, height: 1.3)),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        style: FilledButton.styleFrom(backgroundColor: CF.lap, foregroundColor: CF.ink, minimumSize: const Size(200, 48)),
        child: const Text('Vamos!'),
      ),
    ]);
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.who, required this.onChoose});
  final AssistantWho who;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onChoose,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
            child: Column(children: [
              AssistantAvatar(who: who, pose: AssistantPose.recepcao, size: 124, ring: CF.blue),
              const SizedBox(height: 10),
              Text(who.name, style: CF.body(24, weight: FontWeight.w800)),
              Text(who.role, style: CF.body(15, color: CF.muted)),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: onChoose, child: Text('Escolher ${who.name}')),
              ),
            ]),
          ),
        ),
      );
}

/// Assistente flutuante no canto do Início: avatar, balão e número de pendências.
class FloatingAssistant extends StatefulWidget {
  const FloatingAssistant({super.key, required this.onOpen, this.onFinance});
  final VoidCallback onOpen;
  final VoidCallback? onFinance;

  @override
  State<FloatingAssistant> createState() => _FloatingAssistantState();
}

class _FloatingAssistantState extends State<FloatingAssistant> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // Primeiro acesso: pergunta quem será o assistente — só depois que a escolha
    // salva chegou do banco (quem já escolheu nunca vê a pergunta de novo).
    AssistantPrefs.instance.addListener(_maybeAsk);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAsk());
    // A frase acompanha o relógio ("faltam 3 de 4 hoje").
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _maybeAsk() {
    final prefs = AssistantPrefs.instance;
    if (!mounted || !prefs.shouldAsk) return;
    prefs.markAsked();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) openAssistantChoice(context);
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    AssistantPrefs.instance.removeListener(_maybeAsk);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = BillingStore.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([AssistantPrefs.instance, SecretaryDay.instance, store]),
      builder: (context, _) {
        final prefs = AssistantPrefs.instance;
        if (!prefs.enabled) return const SizedBox.shrink();
        final missions = prefs.filter(todaysMissions(context, onFinance: widget.onFinance));
        final (pose, words) = assistantMood(missions);
        final who = prefs.shown;
        final count = missions.length;
        final urgent = missions.any((m) => m.urgent);
        // Frequência: "sempre" mostra o balão; "normal" só com novidade; "pouco" só com urgência.
        final key = '${DateTime.now().day}:$words';
        final news = missions.isNotEmpty || (prefs.motivational && (prefs.lastMessageKey != key || prefs.shownNow(key)));
        final talk = !prefs.minimized &&
            switch (prefs.frequency) {
              'sempre' => true,
              'pouco' => urgent,
              _ => news,
            };
        if (talk && missions.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) => prefs.rememberMessage(key));
        }
        final avatar = Stack(clipBehavior: Clip.none, children: [
          AssistantAvatar(who: who, pose: pose, size: talk ? 72 : 56),
          if (count > 0)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: urgent ? CF.red : CF.blue,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Text('$count', style: CF.body(13, color: Colors.white, weight: FontWeight.w800)),
              ),
            ),
        ]);
        final width = MediaQuery.sizeOf(context).width;
        return Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (talk)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: math.min(260, width - 130)),
              child: Material(
                color: Colors.white,
                elevation: 4,
                shadowColor: CF.ink.withValues(alpha: .25),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(4),
                  ),
                  side: BorderSide(color: CF.line),
                ),
                child: InkWell(
                  onTap: widget.onOpen,
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 4, 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        Expanded(child: Text(who.name, style: CF.body(13, color: CF.amber, weight: FontWeight.w800))),
                        IconButton(
                          tooltip: 'Minimizar',
                          visualDensity: VisualDensity.compact,
                          iconSize: 18,
                          onPressed: () => prefs.setMinimized(true),
                          icon: const Icon(Icons.close_rounded, color: CF.muted),
                        ),
                      ]),
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Text(words, style: CF.body(15, weight: FontWeight.w700, height: 1.25)),
                      ),
                      const SizedBox(height: 4),
                      Text(count > 0 ? 'Toque para ver as missões' : 'Toque para abrir',
                          style: CF.body(12.5, color: CF.blue, weight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: talk ? 'Minhas missões' : 'Abrir ${who.name}',
            child: GestureDetector(
              onTap: talk ? widget.onOpen : (prefs.minimized ? () => prefs.setMinimized(false) : widget.onOpen),
              child: avatar,
            ),
          ),
        ]);
      },
    );
  }
}
