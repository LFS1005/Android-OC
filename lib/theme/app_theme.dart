import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_strings.dart';
import '../state/appearance_state.dart';

/// Liquid Glass palette (iOS 26/27 inspired, dark).
abstract final class OcColors {
  static const bgTop = Color(0xFF1D222C);
  static const bgBottom = Color(0xFF1B1C23);
  static const bg = Color(0xFF1B1C23);
  static const surface = Color(0x14FFFFFF);
  static const surfaceHigh = Color(0x24FFFFFF);
  static const surfaceSolid = Color(0xFF1A1D26);
  static const border = Color(0x2BFFFFFF);
  static const hairline = Color(0x1FFFFFFF);
  static const text = Color(0xFFF5F7FB);
  static const muted = Color(0xFFB8C0CF);
  static const faint = Color(0xFF8E98A9);
  static const ghost = Color(0xFF6C7688);

  static const defaultAccent = Color(0xFF4DA3FF);
  static const defaultAccentDeep = Color(0xFF0A5BD3);

  static Color accent = defaultAccent;
  static Color accentDeep = defaultAccentDeep;
  static Color onAccent = Color(0xFF04101F);
  static Color accentContainer = Color(0x332E8CFF);

  static const onAccentContainer = Color(0xFFDCEBFF);
  static const green = Color(0xFF30D158);
  static const amber = Color(0xFFFFD60A);
  static const red = Color(0xFFFF453A);
  static const info = Color(0xFF64D2FF);
  static const bubble = Color(0x334DA3FF);
  static const code = Color(0xCC0B0F1A);
  static const codeHeader = Color(0xCC121826);
  static const chrome = Color(0x1FFFFFFF);
  static const sheet = Color(0xE61A1D26);
  static const glowPrimary = Color(0x4751679D);
  static const glowSecondary = Color(0x3D514765);
  static const rule = Color(0x26FFFFFF);

  static void applyAccent(Color value) {
    if (accent == value && accentDeep == Color.lerp(value, Colors.black, 0.38)) return;
    accent = value;
    accentDeep = Color.lerp(value, Colors.black, 0.38) ?? value;
    onAccent = value.computeLuminance() > 0.58 ? const Color(0xFF061021) : Colors.white;
    accentContainer = value.withValues(alpha: 0.22);
  }
}

/// Runtime liquid-glass look controls from appearance settings.
abstract final class OcGlass {
  static double transparency = 0.20;
  static double highlight = 0.42;

  static void apply({required double transparency, required double highlight}) {
    OcGlass.transparency = transparency;
    OcGlass.highlight = highlight;
  }
}

/// Page backdrop: original deep-sea slate gradient + two soft glows,
/// optionally replaced by a user-uploaded background image.
class OcBackdrop extends StatelessWidget {
  const OcBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const _OcBackdropBackground(),
        child,
      ],
    );
  }
}

class _OcBackdropBackground extends ConsumerWidget {
  const _OcBackdropBackground();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final background = ref.watch(appearanceProvider.select((s) => s.backgroundBytes));
    final backgroundBlur = ref.watch(appearanceProvider.select((s) => s.backgroundBlur));
    final backgroundBlurSigma = ref.watch(appearanceProvider.select((s) => s.backgroundBlurSigma));
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [OcColors.bgTop, OcColors.bgBottom],
              ),
            ),
          ),
          if (background == null) ...[
            Positioned(
              top: -150,
              right: -110,
              child: IgnorePointer(
                child: Container(
                  width: 380,
                  height: 380,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [OcColors.glowPrimary, Color(0x0051679D)]),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -170,
              left: -130,
              child: IgnorePointer(
                child: Container(
                  width: 420,
                  height: 420,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [OcColors.glowSecondary, Color(0x00514765)]),
                  ),
                ),
              ),
            ),
          ] else ...[
            Positioned.fill(
              child: IgnorePointer(
                child: _BackgroundImage(
                  bytes: background,
                  blur: backgroundBlur,
                  sigma: backgroundBlurSigma,
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: backgroundBlur
                          ? [
                              Colors.black.withValues(alpha: 0.30),
                              Colors.black.withValues(alpha: 0.42),
                              Colors.black.withValues(alpha: 0.56),
                            ]
                          : [
                              Colors.black.withValues(alpha: 0.48),
                              Colors.black.withValues(alpha: 0.60),
                              Colors.black.withValues(alpha: 0.72),
                            ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BackgroundImage extends StatelessWidget {
  const _BackgroundImage({required this.bytes, required this.blur, required this.sigma});

  final Uint8List bytes;
  final bool blur;
  final double sigma;

  @override
  Widget build(BuildContext context) {
    final image = Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 1080);
    if (!blur || sigma <= 0) return image;
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: ui.TileMode.clamp),
      child: image,
    );
  }
}

BoxDecoration ocCard({Color? color, double radius = 20, bool rim = false}) => BoxDecoration(
      color: color ?? OcColors.surface,
      borderRadius: BorderRadius.circular(radius),
      gradient: color != null
          ? null
          : LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.045),
                OcColors.accent.withValues(alpha: 0.06),
              ],
            ),
      border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 0.9),
      boxShadow: [
        BoxShadow(color: Colors.black.withValues(alpha: 0.24), blurRadius: 18, offset: const Offset(0, 8)),
      ],
    );

BoxDecoration ocPill({Color? color}) => BoxDecoration(
      color: color,
      gradient: color != null
          ? null
          : LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white.withValues(alpha: 0.16), Colors.white.withValues(alpha: 0.05)],
            ),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 0.9),
    );

ThemeData buildOcTheme() {
  final scheme = ColorScheme.dark(
    primary: OcColors.accent,
    onPrimary: OcColors.onAccent,
    primaryContainer: OcColors.accentContainer,
    onPrimaryContainer: OcColors.onAccentContainer,
    secondary: Color(0xFF9CCBFF),
    onSecondary: Color(0xFF06182E),
    secondaryContainer: Color(0x1FFFFFFF),
    onSecondaryContainer: OcColors.text,
    tertiary: Color(0xFFC7B8FF),
    onTertiary: Color(0xFF1B1435),
    surface: OcColors.bg,
    onSurface: OcColors.text,
    onSurfaceVariant: OcColors.muted,
    surfaceContainerLowest: Color(0xFF070B14),
    surfaceContainerLow: Color(0xFF0E1422),
    surfaceContainer: Color(0xFF141A2A),
    surfaceContainerHigh: Color(0xFF1A2133),
    surfaceContainerHighest: Color(0xFF20283D),
    error: OcColors.red,
    onError: Color(0xFF3A0B08),
    outline: Color(0xFF7C8799),
    outlineVariant: Color(0xFF2A3346),
    surfaceTint: Colors.transparent,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: OcColors.bg,
    canvasColor: OcColors.bg,
    splashFactory: InkSparkle.splashFactory,
    splashColor: OcColors.accent.withValues(alpha: 0.08),
    highlightColor: OcColors.accent.withValues(alpha: 0.04),
    textTheme: const TextTheme(
      titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 15, height: 1.5),
      bodyMedium: TextStyle(fontSize: 14, height: 1.5),
      bodySmall: TextStyle(fontSize: 12, height: 1.45, color: OcColors.faint),
      labelLarge: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      labelMedium: TextStyle(fontSize: 11.5, color: OcColors.faint),
      labelSmall: TextStyle(fontSize: 10.5, color: OcColors.faint),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: OcColors.text,
      centerTitle: false,
      titleTextStyle: TextStyle(color: OcColors.text, fontSize: 18, fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: OcColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.16), width: 0.9),
      ),
    ),
    dividerTheme: const DividerThemeData(color: OcColors.border, thickness: 0.8, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0x14FFFFFF),
      hintStyle: const TextStyle(color: OcColors.faint, fontSize: 14),
      labelStyle: const TextStyle(color: OcColors.muted, fontSize: 13),
      helperStyle: const TextStyle(color: OcColors.faint, fontSize: 11),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16), width: 0.9),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: OcColors.accent, width: 1.3),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: OcColors.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: OcColors.red, width: 1.3),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: OcColors.accent,
        foregroundColor: OcColors.onAccent,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: OcColors.text,
        backgroundColor: Colors.white.withValues(alpha: 0.06),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        minimumSize: const Size(0, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: OcColors.accent),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: OcColors.surfaceSolid,
      modalBackgroundColor: OcColors.surfaceSolid,
      surfaceTintColor: Colors.transparent,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: OcColors.surfaceSolid,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(28))),
      titleTextStyle: TextStyle(color: OcColors.text, fontSize: 17, fontWeight: FontWeight.w700),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Color(0xF21A2032),
      contentTextStyle: const TextStyle(color: OcColors.text, fontSize: 13),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.16), width: 0.8),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: OcColors.surfaceSolid,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.16), width: 0.9),
      ),
      textStyle: const TextStyle(color: OcColors.text, fontSize: 14),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : const Color(0xFFE9EEF7)),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? OcColors.accent : const Color(0x33FFFFFF)),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white.withValues(alpha: 0.08),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.16), width: 0.8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: const TextStyle(fontSize: 12, color: OcColors.text),
    ),
  );
}

BoxDecoration ocBackground() => const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [OcColors.bgTop, OcColors.bgBottom],
      ),
    );

String formatRelative(int millis) {
  if (millis <= 0) return '';
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  final now = DateTime.now();
  final diff = now.difference(time);
  if (diff.inSeconds < 60) return trg('刚刚', 'Just now');
  if (diff.inMinutes < 60) return trg('${diff.inMinutes} 分钟前', '${diff.inMinutes} min ago');
  if (diff.inHours < 24) return trg('${diff.inHours} 小时前', '${diff.inHours} h ago');
  if (diff.inDays < 30) return trg('${diff.inDays} 天前', '${diff.inDays} d ago');
  return '${time.year}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';
}
