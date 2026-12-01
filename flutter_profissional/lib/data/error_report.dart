import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Avisa o painel do administrador quando o app encontra um erro
/// (aba Saúde e Segurança). Manda só o texto do erro e o lugar no código,
/// nunca dados dos clientes. No máximo 20 por sessão, sem repetir o mesmo.
class ErrorReport {
  ErrorReport._();

  static const _version = String.fromEnvironment('APP_VERSION', defaultValue: '0.1.0');
  static const _maxPerSession = 20;
  static final _seen = <String>{};
  static int _sent = 0;

  /// Liga o aviso de erros. Chamado uma vez, no início do app.
  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      report(details.exceptionAsString(), details.stack);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      report('$error', stack);
      return false; // segue o caminho normal (aparece no console)
    };
  }

  static String get _platform => kIsWeb ? 'web' : defaultTargetPlatform.name;

  /// Primeira linha do rastro que aponta para o código do Léguno.
  static String place(StackTrace? stack) {
    if (stack == null) return '';
    for (final line in stack.toString().split('\n')) {
      if (line.contains('coachflow_profissional/') || line.contains('lib/')) {
        final m = RegExp(r'([a-z_]+\.dart[: ]\d+)').firstMatch(line);
        if (m != null) return m.group(1)!.replaceAll(' ', ':');
      }
    }
    return '';
  }

  static void report(String message, [StackTrace? stack]) {
    try {
      if (_sent >= _maxPerSession) return;
      final where = place(stack);
      final text = message.length > 400 ? message.substring(0, 400) : message;
      final key = '$text|$where';
      if (!_seen.add(key)) return;
      final db = Supabase.instance.client;
      if (db.auth.currentUser == null) return;
      _sent++;
      unawaited(db
          .rpc('cf_report_error', params: {
            'p_platform': _platform,
            'p_version': _version,
            'p_screen': where,
            'p_message': where.isEmpty ? text : '$text ($where)',
          })
          .then((_) {}, onError: (_) {}));
    } catch (_) {
      // Sem banco (demonstração) ou sem internet: ignora.
    }
  }
}
