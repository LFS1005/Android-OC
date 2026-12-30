import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';

/// iOS 26/27 liquid glass with a cheap, touch-reactive sheen.
///
/// Performance notes: backdrop blur is only used where a real backdrop
/// exists (header, composer, sheets). List rows/cards pass `blur: 0` so
/// scrolling never re-blurs dozens of panels. Touch feedback repaints a
/// single overlay painter instead of rebuilding / re-rasterising the child.
class LiquidGlass extends StatefulWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.borderRadius = 28,
    this.blur = 0,
    this.tint,
    this.backgroundColor,
    this.padding,
    this.margin,
    this.width,
    this.shadow = true,
    this.sheen = 0.12,
    this.fillAlpha = 1,
    this.interactive = false,
    this.touchColor,
  });

  final Widget child;
  final double borderRadius;
  final double blur;
  final Color? tint;
  final Color? backgroundColor;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final bool shadow;
  final double sheen;
  final double fillAlpha;
  final bool interactive;
  final Color? touchColor;

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass> with SingleTickerProviderStateMixin {
  late final AnimationController _press;
  final _touch = ValueNotifier<Offset?>(null);
  final _longPress = ValueNotifier<bool>(false);
  Timer? _longTimer;
  Size? _measuredSize;
  Offset? _downAt;
  bool _down = false;
  double? _radiusKey;
  BorderRadius? _radiusValue;
  double? _fillRadius;
  Color? _fillTint;
  Color? _fillBase;
  double? _fillTransparency;
  double? _fillAlpha;
  BoxDecoration? _fillValue;
  ui.ImageFilter? _blurFilter;
  double? _blurSigma;
  _GlassRimPainter? _rimPainter;
  double? _painterRadius;
  Color? _painterTint;
  double? _painterSheen;
  double? _painterHighlight;
  Color? _painterTouchColor;

  @override
  void initState() {
    super.initState();
    _press = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
  }

  @override
  void dispose() {
    _longTimer?.cancel();
    _press.dispose();
    _touch.dispose();
    _longPress.dispose();
    super.dispose();
  }

  void _downAtPosition(PointerDownEvent event) {
    if (!widget.interactive) return;
    _longTimer?.cancel();
    _down = true;
    _downAt = event.localPosition;
    _touch.value = event.localPosition;
    _longPress.value = false;
    _press.animateTo(1, duration: const Duration(milliseconds: 130), curve: Curves.easeOutCubic);
    _longTimer = Timer(const Duration(milliseconds: 460), () {
      if (mounted && _down) _longPress.value = true;
    });
  }

  void _moveAt(PointerMoveEvent event) {
    if (!widget.interactive || !_down) return;
    final start = _downAt;
    if (start != null && (event.localPosition - start).distance > 12) {
      _release();
      return;
    }
    _touch.value = event.localPosition;
  }

  void _release() {
    _longTimer?.cancel();
    if (!_down) return;
    _down = false;
    _longPress.value = false;
    _press.animateTo(0, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic);
  }

  BorderRadius _borderRadiusFor(double radius) {
    if (_radiusKey == radius && _radiusValue != null) return _radiusValue!;
    _radiusKey = radius;
    _radiusValue = BorderRadius.circular(radius);
    return _radiusValue!;
  }

  ui.ImageFilter _blurFilterFor(double sigma) {
    if (_blurSigma == sigma && _blurFilter != null) return _blurFilter!;
    _blurSigma = sigma;
    _blurFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
    return _blurFilter!;
  }

  _GlassRimPainter _rimPainterFor({
    required double radius,
    required Color tint,
    required double sheen,
    required double highlight,
    required Color touchColor,
  }) {
    if (_rimPainter != null &&
        _painterRadius == radius &&
        _painterTint == tint &&
        _painterSheen == sheen &&
        _painterHighlight == highlight &&
        _painterTouchColor == touchColor) {
      return _rimPainter!;
    }
    _painterRadius = radius;
    _painterTint = tint;
    _painterSheen = sheen;
    _painterHighlight = highlight;
    _painterTouchColor = touchColor;
    _rimPainter = _GlassRimPainter(
      radius: radius,
      tint: tint,
      sheen: sheen,
      highlight: highlight,
      press: _press,
      touch: _touch,
      longPress: _longPress,
      touchColor: touchColor,
    );
    return _rimPainter!;
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius;
    final r = _borderRadiusFor(radius);
    final tint = widget.tint ?? OcColors.accent;
    final fill = _fillDecoration(radius, r, tint, widget.fillAlpha);

    Widget content = DecoratedBox(
      decoration: fill,
      child: widget.padding == null ? widget.child : Padding(padding: widget.padding!, child: widget.child),
    );

    final painter = _rimPainterFor(
      radius: radius,
      tint: tint,
      sheen: widget.sheen,
      highlight: OcGlass.highlight,
      touchColor: widget.touchColor ?? tint,
    );

    if (widget.blur > 0) {
      content = ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: _blurFilterFor(widget.blur),
          child: CustomPaint(foregroundPainter: painter, child: content),
        ),
      );
    } else {
      content = CustomPaint(foregroundPainter: painter, child: content);
    }

    if (widget.shadow && widget.blur > 0) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: content,
      );
    }

    if (widget.interactive) {
      content = _GlassMeasure(
        onChange: (size) {
          if (_measuredSize != size && mounted) setState(() => _measuredSize = size);
        },
        child: content,
      );
      content = AnimatedBuilder(
        animation: _press,
        child: content,
        builder: (context, child) {
          final h = _measuredSize?.height ?? 0;
          final extra = h > 0 && h <= 96 ? (4.5 / h).clamp(0.0, 0.10) : 0.0;
          return Transform.scale(
            scale: 1.0 + extra * _press.value,
            alignment: Alignment.center,
            child: child,
          );
        },
      );
      content = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _downAtPosition,
        onPointerMove: _moveAt,
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: content,
      );
    }

    if (widget.width != null) content = SizedBox(width: widget.width, child: content);
    if (widget.margin != null) content = Padding(padding: widget.margin!, child: content);
    return content;
  }

  BoxDecoration _fillDecoration(double radiusValue, BorderRadius radius, Color tint, double fillAlpha) {
    final t = OcGlass.transparency.clamp(0.0, 1.0);
    final a = fillAlpha.clamp(0.0, 1.0).toDouble();
    final base = widget.backgroundColor;
    if (_fillValue != null &&
        _fillRadius == radiusValue &&
        _fillTint == tint &&
        _fillBase == base &&
        _fillTransparency == t &&
        _fillAlpha == a) {
      return _fillValue!;
    }
    final top = (0.035 + 0.20 * t) * a;
    final mid = (0.012 + 0.055 * t) * a;
    final lens = (0.02 + 0.11 * t) * a;
    Color surface(Color overlay) => base == null ? overlay : Color.alphaBlend(overlay, base);
    _fillRadius = radiusValue;
    _fillTint = tint;
    _fillBase = base;
    _fillTransparency = t;
    _fillAlpha = a;
    _fillValue = BoxDecoration(
      borderRadius: radius,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          surface(Colors.white.withValues(alpha: top)),
          surface(Colors.white.withValues(alpha: mid)),
          surface(tint.withValues(alpha: lens)),
        ],
        stops: const [0, 0.55, 1],
      ),
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.06 + 0.11 * t),
        width: 0.8,
      ),
    );
    return _fillValue!;
  }
}

class _GlassRimPainter extends CustomPainter {
  _GlassRimPainter({
    required this.radius,
    required this.tint,
    required this.sheen,
    required this.highlight,
    required this.press,
    required this.touch,
    required this.longPress,
    required this.touchColor,
  }) : super(repaint: Listenable.merge([press, touch, longPress]));

  final double radius;
  final Color tint;
  final double sheen;
  final double highlight;
  final Animation<double> press;
  final ValueListenable<Offset?> touch;
  final ValueListenable<bool> longPress;
  final Color touchColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final p = press.value;
    final isLong = longPress.value;
    final r = math.min(radius, size.shortestSide / 2);
    final rect = const Offset(0.7, 0.7) & Size(size.width - 1.4, size.height - 1.4);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(math.max(0, r - 0.7)));
    final h = highlight.clamp(0.0, 1.0);
    final sheenFactor = (sheen / 0.12).clamp(0.0, 2.0);
    final glowK = 0.20 + 0.90 * h;

    if (p > 0.001) {
      final center = touch.value ?? rect.center;
      final radiusGlow = size.shortestSide * (isLong ? 1.25 : 0.9) * (0.7 + 0.3 * p);
      final glow = Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: (isLong ? 0.16 : 0.11) * p * glowK),
            touchColor.withValues(alpha: (isLong ? 0.12 : 0.07) * p * glowK),
            Colors.transparent,
          ],
          stops: const [0, 0.38, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radiusGlow));
      canvas.drawRect(Offset.zero & size, glow);
    }

    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25 + p * 0.45
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: (0.08 + 0.34 * h + 0.12 * p).clamp(0.0, 0.75)),
          Colors.white.withValues(alpha: 0.02 + 0.08 * h),
          Colors.white.withValues(alpha: 0.015),
          tint.withValues(alpha: 0.06 + 0.24 * h),
          Colors.white.withValues(alpha: 0.05 + 0.30 * h),
        ],
        stops: const [0, 0.26, 0.58, 0.84, 1],
      ).createShader(rect);
    canvas.drawRRect(rrect, rim);

    final innerRect = rect.deflate(1.4);
    if (innerRect.width > 0 && innerRect.height > 0) {
      final inner = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..shader = LinearGradient(
          begin: Alignment.bottomRight,
          end: Alignment.topLeft,
          colors: [
            Colors.white.withValues(alpha: 0.02 + 0.14 * h),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.015 + 0.11 * h),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(rect);
      canvas.drawRRect(
        RRect.fromRectAndRadius(innerRect, Radius.circular(math.max(0, r - 2))),
        inner,
      );
    }

    final specHeight = math.min(rect.height * 0.32, 18.0);
    if (specHeight > 2) {
      final specRect = Rect.fromLTWH(
        rect.left + rect.width * 0.08,
        rect.top + 1.4,
        rect.width * 0.40,
        specHeight,
      );
      final spec = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: ((0.02 + 0.16 * h) * sheenFactor).clamp(0.0, 0.24)),
            Colors.transparent,
          ],
        ).createShader(specRect);
      canvas.drawRRect(
        RRect.fromRectAndRadius(specRect, Radius.circular(specHeight / 2)),
        spec,
      );
    }
  }

  @override
  bool shouldRepaint(_GlassRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.tint != tint ||
      oldDelegate.sheen != sheen ||
      oldDelegate.highlight != highlight ||
      oldDelegate.touchColor != touchColor;
}

/// Soft translucent chip used for active pills and status badges.
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.tint,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    this.strong = false,
  });

  final Widget child;
  final Color? tint;
  final EdgeInsetsGeometry padding;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = tint ?? Colors.white;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: strong ? 0.24 : 0.15),
            c.withValues(alpha: strong ? 0.22 : 0.10),
            Colors.white.withValues(alpha: 0.05),
          ],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 0.9),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _GlassMeasure extends SingleChildRenderObjectWidget {
  const _GlassMeasure({required this.onChange, required super.child});

  final ValueChanged<Size> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlassMeasure(onChange);

  @override
  void updateRenderObject(BuildContext context, _RenderGlassMeasure renderObject) {
    renderObject.onChange = onChange;
  }
}

class _RenderGlassMeasure extends RenderProxyBox {
  _RenderGlassMeasure(this.onChange);

  ValueChanged<Size> onChange;
  Size? _oldSize;

  @override
  void performLayout() {
    super.performLayout();
    final size = this.size;
    if (_oldSize == size) return;
    _oldSize = size;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(size));
  }
}

/// Glass surface wrapper for modal bottom sheets / pickers.
class GlassSheet extends StatelessWidget {
  const GlassSheet({super.key, required this.child, this.height});

  final Widget child;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: 34,
      blur: 18,
      shadow: false,
      width: double.infinity,
      backgroundColor: OcColors.surfaceSolid,
      child: SizedBox(height: height, child: child),
    );
  }
}

Future<T?> showGlassSheet<T>(
  BuildContext context, {
  required Widget child,
  double? height,
  bool isScrollControlled = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (_) => GlassSheet(height: height, child: child),
  );
}
