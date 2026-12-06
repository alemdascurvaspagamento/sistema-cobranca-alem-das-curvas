import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// War Room: avisa o Daniel quando alguém abre o app.
/// No celular, a primeira abertura conta como instalação.
/// Não envia nome, e-mail nem nada que identifique a pessoa. Falhas são ignoradas.
class WarRoom {
  WarRoom._();

  static const _key = 'leguno_instalado';

  static Future<void> ping() async {
    try {
      final db = Supabase.instance.client;
      if (kIsWeb) {
        await db.rpc('cf_track_visit', params: {'p_kind': 'visita_app', 'p_platform': 'web', 'p_page': Uri.base.path});
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final first = !(prefs.getBool(_key) ?? false);
      await db.rpc('cf_track_visit', params: {
        'p_kind': first ? 'instalacao' : 'visita_app',
        'p_platform': defaultTargetPlatform.name,
      });
      if (first) await prefs.setBool(_key, true);
    } catch (_) {}
  }
}
