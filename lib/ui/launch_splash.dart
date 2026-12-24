import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/app_theme.dart';
import 'launch_splash_paths.dart';

/// Launch screen / project logo: the "OpenCode" wordmark set in Inter Bold
/// (real glyph outlines baked into launch_splash_paths.dart). One quiet light
/// point traces each letter in sequence; each outline then resolves into the
/// cool-white solid wordmark, then a hairline rule and "FOR ANDROID" fade in.
/// The finished mark stays clean with no sheen, pulsing or extra static tail.
class LaunchSplash extends StatefulWidget {
  const LaunchSplash({super.key, required this.progress});

  /// Startup progress in 0..1. The animation speed follows this value.
  final double progress;

  @override
  State<LaunchSplash> createState() => _LaunchSplashState();
}

class _LaunchSplashState extends State<LaunchSplash>
    with SingleTickerProviderStateMixin {
  static const _baseDurationSeconds = 5.2;

  late final Ticker _ticker;
  final ValueNotifier<double> _value = ValueNotifier<double>(0);
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _value.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    if (dt <= 0 || _value.value >= 1) return;
    final progress = widget.progress.clamp(0.0, 1.0).toDouble();
    // Slow while startup is still early, speed up as progress advances.
    final speed = 0.4 + 1.8 * progress;
    final next = (_value.value + dt * speed / _baseDurationSeconds).clamp(0.0, 1.0);
    _value.value = next;
    if (next >= 1) _ticker.stop();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF040507),
      child: SizedBox.expand(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _LaunchSplashPainter(
              animation: _value,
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

const double _traceStartOffset = 0.02;
const double _traceStep = 0.102;
const double _traceSpan = 0.14;

double _traceStart(int i) => _traceStartOffset + i * _traceStep;

double _ramp(double t, double begin, double end) {
  if (t <= begin) return 0;
  if (t >= end) return 1;
  return (t - begin) / (end - begin);
}

double _easeInOutCubic(double t) =>
    t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3).toDouble() / 2;

double _easeOutCubic(double t) => 1 - math.pow(1 - t, 3).toDouble();

class _LaunchSplashPainter extends CustomPainter {
  _LaunchSplashPainter({required this.animation, required this.accent})
      : super(repaint: animation);

  final ValueListenable<double> animation;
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

    _paintBackground(canvas, size);

    final scale = w * 0.84 / _viewWidth;
    final centerY = h * 0.452;
    final cx = w / 2;
    final originX = (w - _viewWidth * scale) / 2 - kLaunchViewMinX * scale;
    final originY = centerY - _viewCenterY * scale;

    const coreColor = Color(0xFFF3F8FF);
    final hotColor = Color.lerp(accent, Colors.white, 0.72) ?? Colors.white;
    final thinColor = Color.lerp(accent, Colors.white, 0.38) ?? Colors.white;

    canvas.save();
    canvas.translate(originX, originY);
    canvas.scale(scale);

    for (var i = 0; i < _letterCount; i++) {
      final g = _glyphs[i];
      final ts = _traceStart(i);
      final local = _easeInOutCubic(_ramp(t, ts, ts + _traceSpan));
      final fillStart = ts + _traceSpan - 0.025;
      final fillA = _ramp(t, fillStart, fillStart + 0.045);
      final skelLife = (1 - _ramp(t, fillStart, fillStart + 0.055))
          .clamp(0.0, 1.0)
          .toDouble();

      // Hairline outline left by the light point.
      if (skelLife > 0.001 && local > 0.001) {
        final dist = (local * g.length).clamp(0.0, g.length);
        if (dist > 0.4) {
          final reveal = g.metric.extractPath(0, dist, startWithMoveTo: true);
          _strokePaint
            ..strokeWidth = 4.0
            ..color = accent.withValues(alpha: 0.22 * skelLife);
          canvas.drawPath(reveal, _strokePaint);
          _strokePaint
            ..strokeWidth = 1.4
            ..color = thinColor.withValues(alpha: 0.72 * skelLife);
          canvas.drawPath(reveal, _strokePaint);
        }
      }

      // The outline resolves quietly into the solid cool-white glyph.
      if (fillA > 0.001) {
        _fillPaint
          ..shader = null
          ..color = accent.withValues(alpha: 0.16 * fillA)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
        canvas.drawPath(g.fill, _fillPaint);
        _fillPaint
          ..color = coreColor.withValues(alpha: fillA)
          ..maskFilter = null;
        canvas.drawPath(g.fill, _fillPaint);
      }

      // Quiet point + short trail tracing the outline.
      final headLife = _ramp(t, ts, ts + 0.03) *
          (1 - _ramp(t, ts + _traceSpan - 0.04, ts + _traceSpan + 0.005));
      if (headLife > 0.001 && local > 0.001) {
        final dist = (local * g.length).clamp(0.0, g.length);
        for (final (len, width, alpha) in const [
          (80.0, 2.0, 0.10),
          (38.0, 3.2, 0.22),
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

    // Hairline rule + "FOR ANDROID": one quiet fade, fixed in place.
    final subP = _ramp(t, 0.85, 0.95);
    if (subP > 0) {
      final wordBottom = originY + kLaunchViewMaxY * scale;
      final ruleY = wordBottom + w * 0.045;
      final subCenterY = ruleY + w * 0.038;
      final ruleHalf = _viewWidth * scale * 0.16 * _easeOutCubic(_ramp(t, 0.83, 0.93));
      if (ruleHalf > 0.5) {
        final rect = Rect.fromCenter(center: Offset(cx, ruleY), width: ruleHalf * 2, height: 1.8);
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
        Offset(cx - painter.width / 2 + fontSize * 0.21, subCenterY - painter.height / 2),
      );
      canvas.restore();
    }
  }

  void _paintHead(Canvas canvas, Offset p, double life, Color hot) {
    const glowRadius = 30.0;
    _fillPaint
      ..shader = RadialGradient(
        colors: [
          accent.withValues(alpha: 0.34 * life),
          accent.withValues(alpha: 0.11 * life),
          accent.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.4, 1.0],
      ).createShader(Rect.fromCircle(center: p, radius: glowRadius));
    canvas.drawCircle(p, glowRadius, _fillPaint);
    _fillPaint.shader = null;

    _fillPaint.color = hot.withValues(alpha: 0.88 * life);
    canvas.drawCircle(p, 4.8, _fillPaint);
    _fillPaint.color = Colors.white.withValues(alpha: 0.96 * life);
    canvas.drawCircle(p, 2.4, _fillPaint);
  }

  void _paintBackground(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bg = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF080B11), Color(0xFF05070B), Color(0xFF020305)],
        stops: [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, bg);
    _paintBloom(canvas, size, Offset(size.width / 2, size.height * 0.452), 0.055);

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
