import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../billing/billing_engine.dart';
import '../billing/billing_store.dart';

/// Mensagens automáticas pelo WhatsApp oficial do Léguno.
///
/// O app guarda no banco (cf_whatsapp_settings) as escolhas do profissional e
/// um resumo do que pode sair: atendimentos dos próximos dias e cobranças em
/// aberto. A função `cf-whatsapp-send` lê isso a cada hora e manda só o que
/// estiver ligado. Nada sai enquanto o profissional não ligar a chave geral.
///
/// Por enquanto aparece só para contas de teste (cf_beta_testers com 'whatsapp').
class WhatsAppAuto extends ChangeNotifier {
  WhatsAppAuto._();
  static final instance = WhatsAppAuto._();

  bool allowed = false; // conta de teste?
  bool loaded = false;

  bool enabled = false;
  bool confirmOn = true;
  int confirmHour = 18;
  bool chargeBeforeOn = true;
  int chargeBeforeDays = 2;
  bool chargeDueOn = true;
  bool chargeLateOn = false;
  int chargeLateDays = 3;
  int chargeHour = 10;
  Set<String> excluded = {};
  String myPhone = '';

  /// Últimas respostas dos clientes (Confirmo / Preciso remarcar).
  List<WaReply> replies = const [];

  Timer? _timer;
  bool _listening = false;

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
      allowed = (await db.rpc('cf_has_beta', params: {'p_feature': 'whatsapp'})) == true;
    } catch (_) {
      allowed = false;
    }
    if (!allowed) {
      notifyListeners();
      return;
    }
    try {
      final rows = await db.from('cf_whatsapp_settings').select().eq('owner_id', uid);
      if (rows.isNotEmpty) _read(rows.first);
      loaded = true;
    } catch (e) {
      debugPrint('Léguno: mensagens automáticas indisponíveis ($e)');
      return;
    }
    notifyListeners();
    unawaited(loadReplies());
    if (!_listening) {
      _listening = true;
      BillingStore.instance.addListener(_changed);
    }
    _changed();
  }

  void _read(Map<String, dynamic> r) {
    enabled = r['enabled'] as bool? ?? false;
    confirmOn = r['confirm_on'] as bool? ?? true;
    confirmHour = (r['confirm_hour'] as num?)?.toInt() ?? 18;
    chargeBeforeOn = r['charge_before_on'] as bool? ?? true;
    chargeBeforeDays = (r['charge_before_days'] as num?)?.toInt() ?? 2;
    chargeDueOn = r['charge_due_on'] as bool? ?? true;
    chargeLateOn = r['charge_late_on'] as bool? ?? false;
    chargeLateDays = (r['charge_late_days'] as num?)?.toInt() ?? 3;
    chargeHour = (r['charge_hour'] as num?)?.toInt() ?? 10;
    excluded = {for (final x in (r['excluded_clients'] as List? ?? const [])) '$x'};
    myPhone = r['my_phone'] as String? ?? '';
  }

  void clear() {
    _timer?.cancel();
    if (_listening) {
      BillingStore.instance.removeListener(_changed);
      _listening = false;
    }
    allowed = false;
    loaded = false;
    enabled = false;
    excluded = {};
    myPhone = '';
    replies = const [];
    notifyListeners();
  }

  void _changed() {
    if (!loaded || _uid == null) return;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 20), () => unawaited(_save()));
  }

  static String _d(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static double _r(double v) => (v * 100).round() / 100;

  /// Resumo do que pode sair: atendimentos dos próximos 8 dias e cobranças
  /// com vencimento entre 20 dias atrás e 10 dias à frente.
  Map<String, Object?> buildPayload() {
    final store = BillingStore.instance;
    final today = store.today;

    final sessions = <Map<String, String>>[];
    for (var i = 0; i < 8; i++) {
      final day = DateTime(today.year, today.month, today.day + i);
      for (final (p, line) in store.sessionsOn(day)) {
        if (!store.happens(line.outcome)) continue;
        var phone = p.phone;
        if (phone.trim().isEmpty) phone = store.payerOf(p)?.phone ?? p.payerPhone;
        sessions.add({'c': p.id, 'n': p.name, 'p': phone, 'd': _d(day), 't': line.time});
      }
    }

    final charges = <Map<String, Object?>>[];
    final seen = <String>{};
    final from = DateTime(today.year, today.month, today.day - 20);
    final to = DateTime(today.year, today.month, today.day + 10);
    for (final m in [DateTime(today.year, today.month - 1), DateTime(today.year, today.month)]) {
      final ref = monthNames[m.month - 1];
      for (final p in store.activePlans) {
        final g = store.groupFor(p);
        final key = g == null ? p.id : (g.head?.id ?? 'r:${g.payerPhone}');
        if (!seen.add('$key|${m.year}-${m.month}')) continue;
        final amount = g == null ? store.remaining(p, month: m) : store.groupRemaining(g, month: m);
        if (amount <= 0) continue;
        final due = g == null ? store.dueDate(p, month: m) : store.groupDue(g, month: m);
        if (due.isBefore(from) || due.isAfter(to)) continue;
        charges.add({
          'k': key,
          'c': g?.head?.id ?? p.id,
          'n': g?.payerName ?? p.name,
          'p': g?.payerPhone ?? p.phone,
          'v': _r(amount),
          'ref': '$ref de ${m.year}',
          'due': _d(due),
        });
      }
    }

    final pro = store.businessName.trim().isNotEmpty ? store.businessName.trim() : store.pixName.trim();
    return {'v': 1, 'gen': DateTime.now().toUtc().toIso8601String(), 'pro': pro, 'sessions': sessions, 'charges': charges};
  }

  Map<String, Object?> _choices() => {
        'enabled': enabled,
        'confirm_on': confirmOn,
        'confirm_hour': confirmHour,
        'charge_before_on': chargeBeforeOn,
        'charge_before_days': chargeBeforeDays,
        'charge_due_on': chargeDueOn,
        'charge_late_on': chargeLateOn,
        'charge_late_days': chargeLateDays,
        'charge_hour': chargeHour,
        'excluded_clients': excluded.toList(),
        'my_phone': myPhone,
      };

  Future<bool> _save({bool includeChoices = false}) async {
    final db = _db;
    final uid = _uid;
    if (db == null || uid == null || !allowed) return false;
    try {
      await db.from('cf_whatsapp_settings').upsert({
        'owner_id': uid,
        if (includeChoices) ..._choices(),
        'payload': buildPayload(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'owner_id');
      return true;
    } catch (e) {
      debugPrint('Léguno: não foi possível guardar as mensagens automáticas ($e)');
      return false;
    }
  }

  /// Muda uma ou mais escolhas e grava. Se falhar, volta como estava.
  Future<bool> update(void Function(WhatsAppAuto w) change) async {
    final before = _choices();
    change(this);
    notifyListeners();
    final ok = await _save(includeChoices: true);
    if (!ok) {
      _read(Map<String, dynamic>.from(before));
      notifyListeners();
    }
    return ok;
  }

  /// O que sairia hoje e amanhã, sem mandar nada.
  Future<(List<WaPreview>, String?)> preview() async {
    final db = _db;
    if (db == null) return (const <WaPreview>[], 'Entre na sua conta.');
    if (!await _save(includeChoices: true)) return (const <WaPreview>[], 'Não foi possível preparar. Confira a internet.');
    try {
      final res = await db.functions.invoke('cf-whatsapp-send', body: {'preview': true});
      final d = res.data;
      if (d is Map && d['items'] is List) {
        return ([for (final x in d['items'] as List) WaPreview.fromJson(Map<String, dynamic>.from(x as Map))], null);
      }
      return (const <WaPreview>[], d is Map && d['error'] != null ? '${d['error']}' : 'Não foi possível ver agora.');
    } catch (_) {
      return (const <WaPreview>[], 'Não foi possível ver agora. Tente de novo.');
    }
  }

  /// Manda uma confirmação de exemplo para o WhatsApp do próprio profissional.
  Future<String?> sendTest() async {
    final db = _db;
    if (db == null) return 'Entre na sua conta.';
    if (!await _save(includeChoices: true)) return 'Não foi possível preparar. Confira a internet.';
    try {
      final res = await db.functions.invoke('cf-whatsapp-send', body: {'test': true});
      final d = res.data;
      if (d is Map && (d['sent'] as num?) == 1) return null;
      return d is Map && d['error'] != null ? '${d['error']}' : 'Não foi possível enviar agora.';
    } on FunctionException catch (e) {
      final d = e.details;
      return d is Map && d['error'] != null ? '${d['error']}' : 'Não foi possível enviar agora.';
    } catch (_) {
      return 'Não foi possível enviar agora. Tente de novo.';
    }
  }

  /// Respostas dos últimos 7 dias.
  Future<void> loadReplies() async {
    final db = _db;
    final uid = _uid;
    if (db == null || uid == null || !allowed) return;
    try {
      final since = DateTime.now().toUtc().subtract(const Duration(days: 7)).toIso8601String();
      final rows = await db
          .from('cf_whatsapp_messages')
          .select('client_id,client_name,kind,ref_date,reply,replied_at')
          .eq('owner_id', uid)
          .not('reply', 'is', null)
          .gte('replied_at', since)
          .order('replied_at', ascending: false)
          .limit(30);
      replies = [for (final r in rows) WaReply.fromJson(r)];
      notifyListeners();
    } catch (_) {}
  }
}

class WaPreview {
  WaPreview({required this.kind, required this.client, required this.date, required this.ok});
  final String kind, client, date;
  final bool ok;

  factory WaPreview.fromJson(Map<String, dynamic> j) => WaPreview(
        kind: '${j['kind']}',
        client: '${j['client'] ?? ''}',
        date: '${j['date'] ?? ''}',
        ok: j['ok'] == true,
      );

  String get label => switch (kind) {
        'confirmacao' => 'Confirmação da aula',
        'cobranca_antes' => 'Lembrete antes do vencimento',
        'cobranca_dia' => 'Lembrete no dia do vencimento',
        'cobranca_atraso' => 'Aviso de pagamento em aberto',
        _ => kind,
      };
}

class WaReply {
  WaReply({required this.clientId, required this.clientName, required this.date, required this.confirmed});
  final String clientId, clientName;
  final DateTime? date;
  final bool confirmed;

  factory WaReply.fromJson(Map<String, dynamic> j) => WaReply(
        clientId: '${j['client_id'] ?? ''}',
        clientName: '${j['client_name'] ?? ''}',
        date: DateTime.tryParse('${j['ref_date'] ?? ''}'),
        confirmed: j['reply'] == 'confirmo',
      );
}
