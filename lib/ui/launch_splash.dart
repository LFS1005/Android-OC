import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

const double _traceEnd = 0.8;
const double _solidAt = 1.05;
const double _revealAt = 2.6;
const double _revealEnd = 3.2;
const double _fadeAt = 3.4;
const double _endAt = 3.7;

const List<double> _bgHues = [30, 335, 268, 218, 175];
const List<double> _textHues = [222, 265, 312, 348];
const double _tintAmount = 0.22;

class _GlyphSpec {
  const _GlyphSpec(this.data, this.width, this.gap);

  final String data;
  final double width;
  final double gap;
}

const List<_GlyphSpec> _glyphSpecs = [
  _GlyphSpec(
    'M0 100 L32 0 L54 0 L86 100 L66 100 L59 78 L27 78 L20 100 Z M43 22 L54.5 62 L31.5 62 Z',
    86,
    0,
  ),
  _GlyphSpec(
    'M0 30 L18 30 L18 39 C23 32 31 29 40 29 C56 29 66 40 66 57 L66 100 L48 100 L48 60 C48 50 43 45 34 45 C25 45 18 52 18 62 L18 100 L0 100 Z',
    66,
    12,
  ),
  _GlyphSpec(
    'M72 0 L72 100 L54 100 L54 91 C49 98 41 101 33 101 C14 101 0 86 0 65 C0 44 14 29 33 29 C41 29 49 32 54 38 L54 0 Z M36 46 C26 46 18 54 18 65 C18 76 26 84 36 84 C46 84 54 76 54 65 C54 54 46 46 36 46 Z',
    72,
    12,
  ),
  _GlyphSpec(
    'M50 -1 C77.6 -1 100 21.8 100 50 C100 78.2 77.6 101 50 101 C22.4 101 0 78.2 0 50 C0 21.8 22.4 -1 50 -1 Z M50 17 C67.1 17 81 31.8 81 50 C81 68.2 67.1 83 50 83 C32.9 83 19 68.2 19 50 C19 31.8 32.9 17 50 17 Z',
    100,
    40,
  ),
  _GlyphSpec(
    'M88 18 C79 6 66 -1 50 -1 C22 -1 0 22 0 50 C0 78 22 101 50 101 C66 101 79 94 88 82 L73 71 C68 79 60 83 50 83 C32 83 19 69 19 50 C19 31 32 17 50 17 C60 17 68 21 73 29 Z',
    88,
    12,
  ),
];

class _Blob {
  const _Blob(this.color, this.x, this.y, this.r, this.speed, this.phase);

  final Color color;
  final double x;
  final double y;
  final double r;
  final double speed;
  final double phase;
}

class _Glyph {
  _Glyph({required this.fill, required this.metrics, required this.lengths})
      : length = lengths.fold(0, (sum, item) => sum + item);

  final ui.Path fill;
  final List<ui.PathMetric> metrics;
  final List<double> lengths;
  final double length;
}

class LaunchSplash extends StatefulWidget {
  const LaunchSplash({
    super.key,
    required this.ready,
    required this.accent,
    required this.onCompleted,
  });

  final bool ready;
  final Color accent;
  final VoidCallback onCompleted;

  @override
  State<LaunchSplash> createState() => _LaunchSplashState();
}

class _SplashFrame {
  const _SplashFrame(this.t, this.clock);

  final double t;
  final double clock;
}

class _LaunchSplashState extends State<LaunchSplash> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<_SplashFrame> _frame = ValueNotifier<_SplashFrame>(const _SplashFrame(0, 0));
  Duration _lastElapsed = Duration.zero;
  double _elapsed = 0;
  double? _exitStartedAt;
  bool _finished = false;
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didUpdateWidget(covariant LaunchSplash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ready && _exitStartedAt == null && _elapsed >= _revealAt) {
      _exitStartedAt = _elapsed;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    if (dt <= 0 || _finished) return;
    _elapsed += dt;
    double t;
    if (_exitStartedAt != null) {
      t = _revealAt + (_elapsed - _exitStartedAt!);
    } else if (_elapsed < _revealAt) {
      t = _elapsed;
    } else {
      t = _revealAt;
      if (widget.ready) {
        _exitStartedAt = _elapsed;
      }
    }
    if (t >= _endAt) {
      _finished = true;
      _ticker.stop();
      _frame.value = _SplashFrame(_endAt, _elapsed);
      _tryComplete();
      return;
    }
    _frame.value = _SplashFrame(t, _elapsed);
  }

  void _tryComplete() {
    if (_notified) return;
    _notified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCompleted();
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _LaunchSplashPainter(
            animation: _frame,
            accent: widget.accent,
          ),
        ),
      ),
    );
  }
}

double _smooth(double value) {
  final x = value.clamp(0.0, 1.0).toDouble();
  return x * x * (3 - 2 * x);
}

double _lerp(double a, double b, double p) => a + (b - a) * p;

List<double> _evenStops(int count) =>
    List<double>.generate(count, (i) => i / (count - 1), growable: false);

double _luminance(Color c) {
  double lin(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
}

Color _hsvColor(double hue, double saturation, double value) =>
    HSVColor.fromAHSV(1, (hue % 360 + 360) % 360, saturation, value).toColor();

double _tintHue(double hue, double? theme) {
  if (theme == null) return hue;
  final diff = (theme - hue + 540) % 360 - 180;
  return (hue + diff * _tintAmount + 360) % 360;
}

Color _textColor(double hue) {
  var v = 0.95;
  var color = _hsvColor(hue, 0.9, v);
  while (_luminance(color) > 0.12 && v > 0.3) {
    v -= 0.02;
    color = _hsvColor(hue, 0.9, v);
  }
  return color;
}

ui.Path _parsePath(String data) {
  final path = ui.Path();
  for (final match in RegExp(r'[MLCZ][^MLCZ]*').allMatches(data)) {
    final token = match.group(0)!;
    final op = token[0];
    final raw = token.substring(1).trim();
    final n = raw.isEmpty ? const <double>[] : raw.split(RegExp(r'\s+')).map(double.parse).toList(growable: false);
    switch (op) {
      case 'M':
        if (n.length >= 2) path.moveTo(n[0], n[1]);
      case 'L':
        if (n.length >= 2) path.lineTo(n[0], n[1]);
      case 'C':
        if (n.length >= 6) path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5]);
      case 'Z':
        path.close();
    }
  }
  return path;
}

ui.Path _transformPath(ui.Path source, double scale, double tx, double ty) {
  final matrix = Float64List.fromList([
    scale, 0, 0, 0,
    0, scale, 0, 0,
    0, 0, 1, 0,
    tx, ty, 0, 1,
  ]);
  return source.transform(matrix);
}

class _LaunchSplashPainter extends CustomPainter {
  _LaunchSplashPainter({
    required this.animation,
    required this.accent,
  }) : super(repaint: animation) {
    _prepareColors();
  }

  final ValueListenable<_SplashFrame> animation;
  final Color accent;

  late List<Color> _bgColors;
  late List<Color> _textColors;
  late Color _accentColor;
  late List<_Blob> _blobs;

  Size? _layoutSize;
  final List<_Glyph> _glyphs = [];
  double _logoBottom = 0;

  void _prepareColors() {
    final hsv = HSVColor.fromColor(accent);
    final themeHue = hsv.saturation < 0.1 ? null : hsv.hue.toDouble();
    _bgColors = _bgHues
        .map((hue) => _hsvColor(_tintHue(hue, themeHue), 0.32, 1))
        .toList(growable: false);
    _textColors = _textHues.map((hue) => _textColor(_tintHue(hue, themeHue))).toList(growable: false);
    _accentColor = themeHue == null ? _bgColors[2] : _hsvColor(themeHue, 0.36, 1);
    _blobs = [
      _Blob(_bgColors[0], 0.05, 0.62, 0.80, 1.1, 3.1),
      _Blob(_bgColors[1], 0.20, 0.18, 0.80, 0.8, 4.2),
      _Blob(_bgColors[2], 0.95, 0.36, 0.80, 1.2, 2.4),
      _Blob(_bgColors[3], 0.25, 0.92, 0.85, 1.3, 0.0),
      _Blob(_bgColors[4], 0.90, 0.82, 0.80, 1.0, 5.3),
      _Blob(_accentColor, 0.55, 0.50, 0.65, 0.9, 1.7),
    ];
  }

  void _layout(Size size) {
    if (_layoutSize == size) return;
    _layoutSize = size;
    _glyphs.clear();
    final total = _glyphSpecs.fold<double>(0, (sum, glyph) => sum + glyph.width + glyph.gap);
    final scale = size.width * 0.72 / total;
    final top = size.height * 0.44 - 50 * scale;
    _logoBottom = top + 100 * scale;
    var x = (size.width - total * scale) / 2;
    for (final spec in _glyphSpecs) {
      x += spec.gap * scale;
      final rawFill = _parsePath(spec.data)..fillType = ui.PathFillType.evenOdd;
      final fill = _transformPath(rawFill, scale, x, top)..fillType = ui.PathFillType.evenOdd;
      final metrics = <ui.PathMetric>[];
      final lengths = <double>[];
      for (final match in RegExp(r'M[^M]*').allMatches(spec.data)) {
        final contour = _transformPath(_parsePath(match.group(0)!), scale, x, top);
        for (final metric in contour.computeMetrics()) {
          metrics.add(metric);
          lengths.add(metric.length);
        }
      }
      _glyphs.add(_Glyph(fill: fill, metrics: metrics, lengths: lengths));
      x += spec.width * scale;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final frame = animation.value;
    final t = frame.t;
    if (t >= _endAt) return;
    final clock = frame.clock;
    _layout(size);
    final reveal = _smooth((t - _revealAt) / (_revealEnd - _revealAt));
    final out = 1 - _smooth((t - _fadeAt) / (_endAt - _fadeAt));
    final rect = Offset.zero & size;
    if (out > 0.001) {
      canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: out));
      _drawColors(canvas, size, t, clock, reveal, rect);
      if (reveal > 0) _punchHole(canvas, size, reveal);
      canvas.restore();
    }
    final logoVisible = 1 - _smooth((t - _revealAt) / 0.25);
    _drawLogo(canvas, size, t, clock, logoVisible, rect);
  }

  void _drawColors(Canvas canvas, Size size, double t, double clock, double reveal, Rect rect) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(w, h),
          _bgColors,
          _evenStops(_bgColors.length),
          TileMode.clamp,
        ),
    );
    final flow = clock * 1.7;
    for (final blob in _blobs) {
      final x = w * (blob.x + 0.22 * math.sin(flow * blob.speed + blob.phase));
      final y = h * (blob.y + 0.12 * math.cos(flow * blob.speed * 1.3 + blob.phase));
      final r = w * blob.r * (1 + 0.18 * math.sin(flow * 2 + blob.phase));
      final shader = ui.Gradient.radial(
        Offset(x, y),
        r,
        [blob.color.withValues(alpha: 0.9), blob.color.withValues(alpha: 0)],
        null,
        TileMode.clamp,
      );
      canvas.drawRect(rect, Paint()..shader = shader);
    }
    if (reveal > 0) {
      final sweep = ui.Gradient.sweep(
        Offset(w / 2, h / 2),
        [..._bgColors, _bgColors.first],
        _evenStops(_bgColors.length + 1),
        TileMode.clamp,
      );
      canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: reveal));
      canvas.save();
      canvas.translate(w / 2, h / 2);
      canvas.rotate(t * 110 * math.pi / 180);
      canvas.translate(-w / 2, -h / 2);
      final radius = math.sqrt(w * w + h * h);
      canvas.drawRect(
        Rect.fromCircle(center: Offset(w / 2, h / 2), radius: radius),
        Paint()..shader = sweep,
      );
      canvas.restore();
      canvas.restore();
    }
  }

  void _punchHole(Canvas canvas, Size size, double p) {
    final w = size.width;
    final h = size.height;
    final coreW = (w - 28) * p;
    final coreH = (h - 28) * p;
    final feather = _lerp(140, 56, p);
    final radius = _lerp(math.min(coreW, coreH) / 2, 36, p * p);
    final strength = _smooth(p * 4);
    const layers = 24;
    final paint = Paint()..blendMode = BlendMode.dstOut;
    for (var i = 0; i <= layers; i++) {
      final grow = feather * (0.5 - i / layers);
      final rw = coreW / 2 + grow;
      final rh = coreH / 2 + grow;
      if (rw <= 0 || rh <= 0) continue;
      paint.color = Colors.white.withValues(alpha: (i == layers ? 1.0 : 0.18) * strength);
      final rect = Rect.fromCenter(center: Offset(w / 2, h / 2), width: rw * 2, height: rh * 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(math.max(0, radius + grow))),
        paint,
      );
    }
  }

  void _drawLogo(Canvas canvas, Size size, double t, double clock, double visible, Rect rect) {
    if (visible <= 0.001) return;
    final w = size.width;
    final shader = ui.Gradient.linear(
      Offset(clock * w * 0.55, 0),
      Offset(clock * w * 0.55 + w * 0.6, w * 0.15),
      _textColors,
      _evenStops(_textColors.length),
      TileMode.mirror,
    );
    final trace = _smooth(t / _traceEnd);
    final fill = _smooth((t - _traceEnd) / (_solidAt - _traceEnd));
    final lineAlpha = 1 - _smooth((t - _solidAt) / 0.2);
    for (final glyph in _glyphs) {
      if (fill > 0) {
        canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: fill * visible));
        canvas.drawPath(glyph.fill, Paint()..shader = shader);
        canvas.restore();
      }
      if (lineAlpha <= 0) continue;
      var left = trace * glyph.length;
      Offset? head;
      final segments = <ui.Path>[];
      for (var i = 0; i < glyph.metrics.length; i++) {
        if (left <= 0) break;
        final metric = glyph.metrics[i];
        final length = glyph.lengths[i];
        final end = math.min(left, length);
        if (end > 0) segments.add(metric.extractPath(0, end, startWithMoveTo: true));
        if (left <= length) {
          final tangent = metric.getTangentForOffset(left);
          if (tangent != null) head = tangent.position;
        }
        left -= length;
      }
      if (segments.isNotEmpty) {
        canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: lineAlpha * visible));
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..shader = shader;
        for (final segment in segments) {
          canvas.drawPath(segment, stroke);
        }
        canvas.restore();
      }
      if (head != null && t < _traceEnd) {
        final glowPaint = Paint()
          ..shader = ui.Gradient.radial(
            head,
            16,
            [
              Colors.white.withValues(alpha: visible),
              Colors.white.withValues(alpha: 0.8 * visible),
              Colors.white.withValues(alpha: 0),
            ],
            const [0, 0.35, 1],
            TileMode.clamp,
          );
        canvas.drawCircle(head, 16, glowPaint);
        canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: visible));
        canvas.drawCircle(head, 3.5, Paint()..shader = shader);
        canvas.restore();
      }
    }
    final sub = _smooth((t - _traceEnd) / 0.35);
    if (sub > 0) {
      final targetWidth = w * 0.68;
      final measure = _subtitlePainter(100, Paint()..color = Colors.white);
      final fontSize = 100 * targetWidth / measure.width;
      final painter = _subtitlePainter(fontSize, Paint()..shader = shader);
      final baseline = _logoBottom + 36;
      final top = baseline - painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: sub * visible));
      painter.paint(canvas, Offset(w / 2 - painter.width / 2, top));
      canvas.restore();
    }
  }

  TextPainter _subtitlePainter(double fontSize, Paint foreground) {
    return TextPainter(
      text: TextSpan(
        text: 'OPENCODE FOR ANDROID',
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          letterSpacing: fontSize * 0.2,
          height: 1,
          foreground: foreground,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  @override
  bool shouldRepaint(covariant _LaunchSplashPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.animation != animation;
}
