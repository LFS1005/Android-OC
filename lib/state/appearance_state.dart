import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const defaultAccent = Color(0xFF4DA3FF);
const accentPresets = <Color>[
  Color(0xFF4DA3FF),
  Color(0xFF34C759),
  Color(0xFFFF9F0A),
  Color(0xFFFF453A),
  Color(0xFFBF5AF2),
  Color(0xFF64D2FF),
  Color(0xFFFFD60A),
  Color(0xFFFF375F),
];

class AppearanceState {
  const AppearanceState({
    this.accent = defaultAccent,
    this.backgroundBytes,
    this.backgroundBlur = true,
    this.backgroundBlurSigma = 14,
    this.glassTransparency = 0.20,
    this.glassHighlight = 0.42,
    this.autoExpandThinking = true,
  });

  final Color accent;
  final Uint8List? backgroundBytes;
  final bool backgroundBlur;
  final double backgroundBlurSigma;
  final double glassTransparency;
  final double glassHighlight;
  final bool autoExpandThinking;

  bool get hasBackground => backgroundBytes != null;

  AppearanceState copyWith({
    Color? accent,
    Uint8List? backgroundBytes,
    bool clearBackground = false,
    bool? backgroundBlur,
    double? backgroundBlurSigma,
    double? glassTransparency,
    double? glassHighlight,
    bool? autoExpandThinking,
  }) =>
      AppearanceState(
        accent: accent ?? this.accent,
        backgroundBytes: clearBackground ? null : (backgroundBytes ?? this.backgroundBytes),
        backgroundBlur: backgroundBlur ?? this.backgroundBlur,
        backgroundBlurSigma: backgroundBlurSigma ?? this.backgroundBlurSigma,
        glassTransparency: glassTransparency ?? this.glassTransparency,
        glassHighlight: glassHighlight ?? this.glassHighlight,
        autoExpandThinking: autoExpandThinking ?? this.autoExpandThinking,
      );
}

class AppearanceController extends Notifier<AppearanceState> {
  static const _accentKey = 'appearance.accent';
  static const _backgroundKey = 'appearance.background';
  static const _backgroundBlurKey = 'appearance.background_blur';
  static const _backgroundBlurSigmaKey = 'appearance.background_blur_sigma';
  static const _transparencyKey = 'appearance.glass_transparency_v2';
  static const _highlightKey = 'appearance.glass_highlight';
  static const _autoExpandThinkingKey = 'appearance.auto_expand_thinking';

  @override
  AppearanceState build() {
    Future.microtask(_restore);
    return const AppearanceState();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final accentValue = prefs.getInt(_accentKey);
      final encoded = prefs.getString(_backgroundKey);
      Uint8List? bytes;
      if (encoded != null && encoded.isNotEmpty) {
        try {
          bytes = base64Decode(encoded);
        } catch (_) {}
      }
      state = AppearanceState(
        accent: accentValue == null ? defaultAccent : Color(accentValue),
        backgroundBytes: bytes,
        backgroundBlur: prefs.getBool(_backgroundBlurKey) ?? true,
        backgroundBlurSigma: (prefs.getDouble(_backgroundBlurSigmaKey) ?? 14).clamp(0, 30).toDouble(),
        glassTransparency: prefs.getDouble(_transparencyKey) ?? 0.20,
        glassHighlight: prefs.getDouble(_highlightKey) ?? 0.42,
        autoExpandThinking: prefs.getBool(_autoExpandThinkingKey) ?? true,
      );
    } catch (_) {}
  }

  Future<void> setAccent(Color color) async {
    state = state.copyWith(accent: color);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_accentKey, color.toARGB32());
    } catch (_) {}
  }

  Future<void> setAutoExpandThinking(bool value) async {
    state = state.copyWith(autoExpandThinking: value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoExpandThinkingKey, value);
    } catch (_) {}
  }

  Future<void> setGlass({double? transparency, double? highlight, bool persist = false}) async {
    state = state.copyWith(glassTransparency: transparency, glassHighlight: highlight);
    if (!persist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_transparencyKey, state.glassTransparency);
      await prefs.setDouble(_highlightKey, state.glassHighlight);
    } catch (_) {}
  }

  Future<void> setBackgroundBlur({bool? enabled, double? sigma, bool persist = true}) async {
    state = state.copyWith(
      backgroundBlur: enabled,
      backgroundBlurSigma: sigma?.clamp(0, 30).toDouble(),
    );
    if (!persist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_backgroundBlurKey, state.backgroundBlur);
      await prefs.setDouble(_backgroundBlurSigmaKey, state.backgroundBlurSigma);
    } catch (_) {}
  }

  Future<bool> pickBackground() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 86,
      );
      if (picked == null) return false;
      final bytes = await picked.readAsBytes();
      state = state.copyWith(backgroundBytes: bytes);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_backgroundKey, base64Encode(bytes));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearBackground() async {
    state = state.copyWith(clearBackground: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_backgroundKey);
    } catch (_) {}
  }
}

final appearanceProvider = NotifierProvider<AppearanceController, AppearanceState>(AppearanceController.new);
