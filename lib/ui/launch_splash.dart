import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'launch_splash_paths.dart';

/// Launch screen: the "OpenCode" wordmark set in Inter Bold (real glyph
/// outlines baked into launch_splash_paths.dart). A soft comet relays letter
/// by letter around each outline, each letter then fills in, a sheen sweeps
/// across the word and "FOR ANDROID" fades in beneath a hairline rule.
class LaunchSplash extends StatefulWidget {
  const LaunchSplash({super.key, required this.onCompleted});

  final VoidCallback onCompleted;

  @override
  State<LaunchSplash> createState() => _LaunchSplashState();
}

class _LaunchSplashState extends State<LaunchSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_notified) {
          _notified = true;
          widget.onCompleted();
        }
      });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF040507),
      child: SizedBox.expand(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _LaunchSplashPainter(
              animation: _controller,
              accent: OcColors.accent,
            ),
          ),
        ),
      ),
    );
  }
}

/// One letter: filled font outline plus a trace path (outline contours
/// concatenated) whose arc length drives the comet.
class _Glyph {
  _Glyph(List<List<Offset>> polys) {
    final fill = Path();
    final trace = Path();
    var first = true;
    for (final poly in polys) {
      if (poly.isEmpty) continue;
      final p = Path()..moveTo(poly.first.dx, poly.first.dy);
      for (var i = 1; i < poly.length; i++) {
        p.lineTo(poly[i].dx, poly[i].dy);
      }
      p.close();
      fill.addPath(p, Offset.zero);
      if (first) {
        trace.moveTo(poly.first.dx, poly.first.dy);
        first = false;
      } else {
        trace.lineTo(poly.first.dx, poly.first.dy);
      }
      for (var i = 1; i < poly.length; i++) {
        trace.lineTo(poly[i].dx, poly[i].dy);
      }
    }
    this.fill = fill;
    tracePath = trace;
    metric = trace.computeMetrics().toList(growable: false).first;
    length = metric.length;
  }

  late final Path fill;
  late final Path tracePath;
  late final PathMetric metric;
  late final double length;
}

final List<_Glyph> _glyphs =
    kLaunchLetterPolys.map(_Glyph.new).toList(growable: false);

const double _viewWidth = kLaunchViewMaxX - kLaunchViewMinX;
const double _viewHeight = kLaunchViewMaxY - kLaunchViewMinY;
const double _viewCenterY = kLaunchViewMinY + _viewHeight / 2;
const int _letterCount = 8;

const double _traceStep = 0.032;
const double _traceSpan = 0.30;

double _traceStart(int i) => i * _traceStep;

double _ramp(double t, double begin, double end) {
  if (t <= begin) return 0;
  if (t >= end) return 1;
  return (t - begin) / (end - begin);
}

double _easeInOutCubic(double t) =>
    t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3).toDouble() / 2;

double _easeOutCubic(double t) => 1 - math.pow(1 - t, 3).toDouble();

double _easeOutExpo(double t) =>
    t >= 1 ? 1 : 1 - math.pow(2, -10 * t).toDouble();

double _lerp(double a, double b, double t) => a + (b - a) * t;

class _LaunchSplashPainter extends CustomPainter {
  _LaunchSplashPainter({required this.animation, required this.accent})
      : super(repaint: animation);

  final Animation<double> animation;
  final Color accent;

  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;

  double? _subtitleFontSize;
  TextPainter? _subtitle;

  TextPainter _subtitlePainter(double fontSize) {
    if (_subtitle != null && _subtitleFontSize == fontSize) return _subtitle!;
    _subtitleFontSize = fontSize;
    final color = Color.lerp(Colors.white, accent, 0.12) ?? Colors.white;
    _subtitle = TextPainter(
      text: TextSpan(
        text: 'FOR ANDROID',
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
          letterSpacing: fontSize * 0.42,
          height: 1.0,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return _subtitle!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value.clamp(0.0, 1.0).toDouble();
    final w = size.width;
    final h = size.height;

    _paintBackground(canvas, size, t);

    final scale0 = w * 0.84 / _viewWidth;
    final centerY = h * 0.452;
    final originX0 = (w - _viewWidth * scale0) / 2 - kLaunchViewMinX * scale0;
    final originY0 = centerY - _viewCenterY * scale0;
    final cam = _lerp(0.985, 1.0, _easeOutCubic(_ramp(t, 0.0, 0.72)));
    final cx = w / 2;
    final scale = scale0 * cam;
    final originX = cx + (originX0 - cx) * cam;
    final originY = centerY + (originY0 - centerY) * cam;

    final fillGlobal = _easeOutCubic(_ramp(t, 0.50, 0.78));
    final coreColor =
        Color.lerp(accent, const Color(0xFFF3F8FF), fillGlobal) ?? accent;
    final hotColor = Color.lerp(accent, Colors.white, 0.78) ?? Colors.white;
    final thinColor = Color.lerp(accent, Colors.white, 0.45) ?? Colors.white;

    canvas.save();
    canvas.translate(originX, originY);
    canvas.scale(scale);

    for (var i = 0; i < _letterCount; i++) {
      final g = _glyphs[i];
      final ts = _traceStart(i);
      final local = _easeInOutCubic(_ramp(t, ts, ts + _traceSpan));
      final fillI = _easeOutExpo(_ramp(t, ts + _traceSpan - 0.07, ts + _traceSpan + 0.13));
      final fillA = _ramp(t, ts + _traceSpan - 0.07, ts + _traceSpan + 0.01);
      final skelLife = (1 - _ramp(t, ts + _traceSpan - 0.03, ts + _traceSpan + 0.13))
          .clamp(0.0, 1.0)
          .toDouble();

      // Hairline outline skeleton left by the comet.
      if (skelLife > 0.001 && local > 0.001) {
        final dist = (local * g.length).clamp(0.0, g.length);
        if (dist > 0.4) {
          final reveal = g.metric.extractPath(0, dist, startWithMoveTo: true);
          _strokePaint
            ..strokeWidth = 5.0
            ..color = accent.withValues(alpha: 0.35 * skelLife);
          canvas.drawPath(reveal, _strokePaint);
          _strokePaint
            ..strokeWidth = 1.8
            ..color = thinColor.withValues(alpha: 0.85 * skelLife);
          canvas.drawPath(reveal, _strokePaint);
        }
      }

      // Filled glyph: soft bloom + sheened core.
      if (fillA > 0.001) {
        _fillPaint
          ..shader = null
          ..color = accent.withValues(alpha: 0.26 * fillA * fillI)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
        canvas.drawPath(g.fill, _fillPaint);
        _fillPaint.maskFilter = null;

        _fillPaint
          ..shader = _coreShader(coreColor.withValues(alpha: fillA), t)
          ..color = coreColor.withValues(alpha: fillA);
        canvas.drawPath(g.fill, _fillPaint);
        _fillPaint.shader = null;
      }

      // Comet + trail.
      final headLife = _ramp(t, ts, ts + 0.035) *
          (1 - _ramp(t, ts + _traceSpan - 0.045, ts + _traceSpan + 0.01));
      if (headLife > 0.001 && local > 0.001) {
        final dist = (local * g.length).clamp(0.0, g.length);
        for (final (len, width, alpha) in const [
          (90.0, 2.6, 0.16),
          (45.0, 4.2, 0.34),
        ]) {
          final start = math.max(0.0, dist - len);
          if (dist - start < 0.5) continue;
          final seg = g.metric.extractPath(start, dist, startWithMoveTo: true);
          _strokePaint
            ..strokeWidth = width
            ..color = hotColor.withValues(alpha: alpha * headLife);
          canvas.drawPath(seg, _strokePaint);
        }
        final tangent = g.metric.getTangentForOffset(dist);
        if (tangent != null) _paintHead(canvas, tangent.position, headLife, hotColor);
      }
    }

    canvas.restore();

    // --- Hairline rule + subtitle -----------------------------------------
    final subP = _ramp(t, 0.74, 0.92);
    if (subP > 0) {
      final rise = _easeOutCubic(subP);
      final wordBottom = originY + kLaunchViewMaxY * scale;
      final ruleY = wordBottom + w * 0.045 + (1 - rise) * w * 0.012;
      final subCenterY = ruleY + w * 0.038 + (1 - rise) * w * 0.014;

      final ruleHalf = _viewWidth * scale * 0.16 * _easeOutCubic(_ramp(t, 0.70, 0.88));
      if (ruleHalf > 0.5) {
        final rect = Rect.fromCenter(
            center: Offset(cx, ruleY), width: ruleHalf * 2, height: 1.8);
        final rulePaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              accent.withValues(alpha: 0.0),
              accent.withValues(alpha: 0.55 * subP),
              accent.withValues(alpha: 0.0),
            ],
          ).createShader(rect);
        canvas.drawRect(rect, rulePaint);
      }

      final fontSize = (w * 0.030).clamp(11.0, 16.0);
      final painter = _subtitlePainter(fontSize);
      canvas.saveLayer(
        Rect.fromCenter(
          center: Offset(cx, subCenterY),
          width: painter.width + 80,
          height: painter.height + 60,
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.62 * subP),
      );
      painter.paint(
        canvas,
        Offset(cx - painter.width / 2 + fontSize * 0.21,
            subCenterY - painter.height / 2),
      );
      canvas.restore();
    }
  }

  /// Core fill: cool white body with a specular band sweeping across the word.
  Shader _coreShader(Color base, double t) {
    final sweep = _ramp(t, 0.60, 0.86);
    final band = _lerp(-0.25, 1.25, sweep);
    final bright =
        (Color.lerp(base, Colors.white, 0.85) ?? Colors.white)
            .withValues(alpha: base.a);
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [base, base, bright, base, base],
      stops: [
        0.0,
        (band - 0.16).clamp(0.0, 1.0),
        band.clamp(0.0, 1.0),
        (band + 0.16).clamp(0.0, 1.0),
        1.0,
      ],
    ).createShader(
        Rect.fromLTWH(kLaunchViewMinX, 0, _viewWidth, 1));
  }

  void _paintHead(Canvas canvas, Offset p, double life, Color hot) {
    const glowRadius = 36.0;
    _fillPaint
      ..shader = RadialGradient(
        colors: [
          accent.withValues(alpha: 0.42 * life),
          accent.withValues(alpha: 0.14 * life),
          accent.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.4, 1.0],
      ).createShader(Rect.fromCircle(center: p, radius: glowRadius));
    canvas.drawCircle(p, glowRadius, _fillPaint);
    _fillPaint.shader = null;

    _fillPaint.color = hot.withValues(alpha: 0.9 * life);
    canvas.drawCircle(p, 6.4, _fillPaint);
    _fillPaint.color = Colors.white.withValues(alpha: 0.98 * life);
    canvas.drawCircle(p, 3.1, _fillPaint);
  }

  void _paintBackground(Canvas canvas, Size size, double t) {
    final rect = Offset.zero & size;
    final bg = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF080B11), Color(0xFF05070B), Color(0xFF020305)],
        stops: [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, bg);

    final bloomP = _easeOutCubic(_ramp(t, 0.48, 0.82));
    if (bloomP > 0) {
      _paintBloom(canvas, size, Offset(size.width / 2, size.height * 0.452),
          0.10 * bloomP);
    }
    if (t > 0.86) {
      final breathe = 0.5 + 0.5 * math.sin((t - 0.86) / 0.14 * math.pi);
      _paintBloom(canvas, size, Offset(size.width / 2, size.height * 0.452),
          0.05 + 0.02 * breathe);
    }

    final vig = Paint()
      ..shader = const RadialGradient(
        center: Alignment.center,
        radius: 0.92,
        colors: [Color(0x00000000), Color(0x8C000000)],
        stops: [0.60, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, vig);
  }

  void _paintBloom(Canvas canvas, Size size, Offset center, double amount) {
    if (amount <= 0.001) return;
    final radius = size.width * 0.58;
    final shader = RadialGradient(
      colors: [
        accent.withValues(alpha: amount),
        accent.withValues(alpha: amount * 0.4),
        accent.withValues(alpha: 0.0),
      ],
      stops: const [0.0, 0.45, 1.0],
    ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _LaunchSplashPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.animation != animation;
}
