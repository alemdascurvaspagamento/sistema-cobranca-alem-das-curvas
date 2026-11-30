import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui/cf_theme.dart';
import '../ui/motion.dart';

/// As poses da Léa, a secretária do Léguno.
enum LeaPose {
  /// Acenando: há algo urgente.
  wave,

  /// Com a prancheta: há missões do dia.
  clipboard,

  /// Com o café: tudo em dia.
  coffee,
}

/// A Léa desenhada e animada no próprio app (sem arquivos de fora).
/// Ao aparecer, ela se mexe por alguns segundos e depois só respira de leve.
/// Com "reduzir movimento" ligado no celular, fica parada.
class LeaAvatar extends StatefulWidget {
  const LeaAvatar({super.key, required this.pose, this.size = 120, this.animate = true});
  final LeaPose pose;
  final double size;
  final bool animate;

  @override
  State<LeaAvatar> createState() => _LeaAvatarState();
}

class _LeaAvatarState extends State<LeaAvatar> with TickerProviderStateMixin {
  // Movimento de chegada (aceno ou balanço), 4 segundos.
  late final AnimationController _intro =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 4000));
  // Respiração bem leve depois da chegada.
  late final AnimationController _breath =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.animate || reduceMotion(context)) {
      _intro.value = 1;
      return;
    }
    _intro.forward().whenComplete(() {
      if (mounted) _breath.repeat(reverse: true);
    });
  }

  @override
  void didUpdateWidget(LeaAvatar old) {
    super.didUpdateWidget(old);
    // Mudou de pose (ex.: terminou as missões): mexe de novo, rapidinho.
    if (old.pose != widget.pose && widget.animate && !reduceMotion(context)) {
      _breath.stop();
      _intro.forward(from: .55).whenComplete(() {
        if (mounted) _breath.repeat(reverse: true);
      });
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Léa, sua secretária',
      image: true,
      child: SizedBox(
        width: widget.size,
        height: widget.size * 1.15,
        child: AnimatedBuilder(
          animation: Listenable.merge([_intro, _breath]),
          builder: (context, _) => CustomPaint(
            painter: _LeaPainter(
              pose: widget.pose,
              intro: _intro.value,
              breath: Curves.easeInOut.transform(_breath.value),
            ),
          ),
        ),
      ),
    );
  }
}

class _LeaPainter extends CustomPainter {
  _LeaPainter({required this.pose, required this.intro, required this.breath});
  final LeaPose pose;
  final double intro; // 0 → 1 durante a chegada
  final double breath; // 0 → 1 → 0 depois

  static const skin = Color(0xFFF0C4A0);
  static const hair = Color(0xFF3A2A22);
  static const shirt = CF.blue;
  static const badge = CF.lap;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 120; // desenho feito numa caixa de 120 x 138
    canvas.save();
    canvas.scale(s);

    // Movimento: enquanto chega, um balanço; depois, respiração.
    final moving = intro < 1;
    final wobble = moving ? math.sin(intro * math.pi * 6) * (1 - intro) : 0.0;
    final lift = moving ? -4 * math.sin(intro * math.pi) : -1.2 * breath;
    canvas.translate(0, lift);

    final fill = Paint()..isAntiAlias = true;

    // Sombra no chão.
    fill.color = CF.ink.withValues(alpha: .08);
    canvas.drawOval(Rect.fromCenter(center: Offset(60, 134 - lift), width: 70, height: 8), fill);

    // Cabelo atrás.
    fill.color = hair;
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: const Offset(60, 42), width: 52, height: 56), const Radius.circular(24)),
        fill);

    // Corpo (camisa) com o crachá.
    fill.color = shirt;
    canvas.drawRRect(
        RRect.fromRectAndCorners(const Rect.fromLTWH(30, 74, 60, 58),
            topLeft: const Radius.circular(26), topRight: const Radius.circular(26),
            bottomLeft: const Radius.circular(10), bottomRight: const Radius.circular(10)),
        fill);
    fill.color = Colors.white.withValues(alpha: .9);
    canvas.drawPath(Path()..moveTo(52, 74)..lineTo(60, 86)..lineTo(68, 74)..close(), fill);
    fill.color = badge;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(40, 94, 16, 12), const Radius.circular(3)), fill);
    final tp = TextPainter(
      text: const TextSpan(text: 'L', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: CF.ink)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(48 - tp.width / 2, 100 - tp.height / 2));

    // Pescoço e rosto.
    fill.color = skin;
    canvas.drawRect(const Rect.fromLTWH(54, 62, 12, 14), fill);
    canvas.drawCircle(const Offset(60, 48), 20, fill);

    // Franja.
    fill.color = hair;
    canvas.drawPath(
        Path()
          ..moveTo(40, 46)
          ..quadraticBezierTo(42, 26, 62, 26)
          ..quadraticBezierTo(80, 27, 80, 44)
          ..quadraticBezierTo(68, 36, 52, 38)
          ..quadraticBezierTo(44, 40, 40, 46)
          ..close(),
        fill);

    // Olhos e sorriso.
    final line = Paint()
      ..color = CF.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    if (pose == LeaPose.coffee) {
      // Olhos fechados, satisfeita.
      canvas.drawArc(Rect.fromCenter(center: const Offset(53, 49), width: 6, height: 4), math.pi, math.pi, false, line);
      canvas.drawArc(Rect.fromCenter(center: const Offset(67, 49), width: 6, height: 4), math.pi, math.pi, false, line);
    } else {
      fill.color = CF.ink;
      canvas.drawCircle(const Offset(53, 49), 2, fill);
      canvas.drawCircle(const Offset(67, 49), 2, fill);
    }
    canvas.drawArc(Rect.fromCenter(center: const Offset(60, 55), width: 12, height: 8), .2, math.pi - .4, false, line);
    fill.color = const Color(0xFFE89A8A).withValues(alpha: .45);
    canvas.drawCircle(const Offset(48, 55), 3, fill);
    canvas.drawCircle(const Offset(72, 55), 3, fill);

    final arm = Paint()
      ..color = shirt
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    fill.color = skin;

    switch (pose) {
      case LeaPose.wave:
        // Braço direito levantado, acenando.
        final angle = -1.05 + wobble * .45 + (moving ? 0 : breath * .06);
        const shoulder = Offset(86, 84);
        final hand = shoulder + Offset(math.cos(angle) * 30, math.sin(angle) * 30);
        canvas.drawLine(shoulder, hand, arm);
        canvas.drawCircle(hand, 6.5, fill);
        canvas.drawLine(const Offset(34, 86), const Offset(30, 116), arm);
        canvas.drawCircle(const Offset(30, 118), 6, fill);
      case LeaPose.clipboard:
        // Prancheta na frente, inclinando de leve.
        canvas.save();
        canvas.translate(78, 104);
        canvas.rotate(.18 + wobble * .12);
        final board = Paint()..color = CF.amber;
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-13, -18, 26, 34), const Radius.circular(4)), board);
        board.color = Colors.white;
        canvas.drawRect(const Rect.fromLTWH(-9, -12, 18, 24), board);
        final rule = Paint()
          ..color = CF.ink.withValues(alpha: .35)
          ..strokeWidth = 1.4;
        for (var y = -7.0; y <= 7; y += 5) {
          canvas.drawLine(Offset(-6, y), Offset(6, y), rule);
        }
        board.color = CF.ink;
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-5, -21, 10, 5), const Radius.circular(2)), board);
        canvas.restore();
        canvas.drawLine(const Offset(86, 86), const Offset(84, 104), arm);
        canvas.drawCircle(const Offset(82, 106), 6, fill);
        canvas.drawLine(const Offset(34, 86), const Offset(30, 116), arm);
        canvas.drawCircle(const Offset(30, 118), 6, fill);
      case LeaPose.coffee:
        // Xícara de café na mão, levantando um pouquinho.
        final up = moving ? math.sin(intro * math.pi * 2).abs() * 4 : breath * 1.5;
        canvas.drawLine(const Offset(86, 86), Offset(84, 102 - up), arm);
        final cup = Paint()..color = Colors.white;
        final cupRect = Rect.fromLTWH(74, 96 - up, 18, 16);
        canvas.drawRRect(RRect.fromRectAndRadius(cupRect, const Radius.circular(4)), cup);
        final rim = Paint()
          ..color = CF.ink.withValues(alpha: .5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        canvas.drawRRect(RRect.fromRectAndRadius(cupRect, const Radius.circular(4)), rim);
        canvas.drawArc(Rect.fromLTWH(90, 100 - up, 8, 8), -math.pi / 2, math.pi, false, rim);
        final steam = Paint()
          ..color = CF.muted.withValues(alpha: .5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(
            Path()
              ..moveTo(80, 92 - up)
              ..quadraticBezierTo(77, 88 - up, 80, 84 - up)
              ..quadraticBezierTo(83, 80 - up, 80, 76 - up),
            steam);
        canvas.drawPath(
            Path()
              ..moveTo(86, 92 - up)
              ..quadraticBezierTo(83, 88 - up, 86, 84 - up),
            steam);
        canvas.drawCircle(Offset(82, 106 - up), 6, fill);
        canvas.drawLine(const Offset(34, 86), const Offset(30, 116), arm);
        canvas.drawCircle(const Offset(30, 118), 6, fill);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_LeaPainter old) => old.pose != pose || old.intro != intro || old.breath != breath;
}
