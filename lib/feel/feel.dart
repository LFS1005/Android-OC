import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'feel_patterns.dart';

export 'feel_patterns.dart' show Haptic, Beat;

@immutable
class FeelPrefs {
  const FeelPrefs({this.haptics = true, this.streamHaptics = true, this.strength = 1});

  final bool haptics;
  final bool streamHaptics;
  final double strength;

  FeelPrefs copyWith({bool? haptics, bool? streamHaptics, double? strength}) => FeelPrefs(
        haptics: haptics ?? this.haptics,
        streamHaptics: streamHaptics ?? this.streamHaptics,
        strength: (strength ?? this.strength).clamp(0.0, 1.0).toDouble(),
      );
}

/// What a reply adds as it streams in.
enum StreamBeat { words, paragraph, code }

final _paragraphBreak = RegExp(r'\n[ \t]*\n|\n(?:#{1,6} |[-*+] |\d+[.)] |> )');

/// Ported from dsh-Go: a streaming reply's texture, piece by piece.
class StreamTexture {
  int _last = -1;
  String _tail = '';
  int _fences = 0;
  int _tickRun = 0;

  StreamBeat? next(String text) {
    final last = _last;
    final grown = last >= 0 && text.length >= last && text.startsWith(_tail, last - _tail.length);
    if (!grown) {
      _fences = 0;
      _tickRun = 0;
      _fencesIn(text, 0);
      _remember(text);
      return null;
    }
    if (text.length == last) return null;
    final fences = _fencesIn(text, last);
    _remember(text);
    if (fences > 0) return StreamBeat.paragraph;
    if (_fences.isOdd) return StreamBeat.code;
    if (_paragraphBreak.allMatches(text, last - 8 < 0 ? 0 : last - 8).any((m) => m.end > last)) {
      return StreamBeat.paragraph;
    }
    return StreamBeat.words;
  }

  int _fencesIn(String text, int from) {
    var fences = 0;
    for (var i = from; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x60) {
        if (++_tickRun == 3) fences++;
      } else {
        _tickRun = 0;
      }
    }
    _fences += fences;
    return fences;
  }

  void reset() {
    _last = -1;
    _tail = '';
    _fences = 0;
    _tickRun = 0;
  }

  void _remember(String text) {
    _last = text.length;
    final from = text.length - 8 < 0 ? 0 : text.length - 8;
    _tail = text.substring(from);
  }
}

VoidCallback? feelTap(VoidCallback? onTap, [Haptic kind = Haptic.tap]) =>
    onTap == null ? null : () => Feel.unlessFelt(onTap, kind);

VoidCallback? feelPress(VoidCallback? onLongPress) => feelTap(onLongPress, Haptic.press);

ValueChanged<bool?>? feelCheck(ValueChanged<bool?>? onChanged) => onChanged == null
    ? null
    : (value) {
        Feel.toggle(value ?? false);
        onChanged(value);
      };

ValueChanged<T>? feelPick<T>(ValueChanged<T>? onChanged) => onChanged == null
    ? null
    : (value) {
        Feel.tick();
        onChanged(value);
      };

Future<void> Function() feelRefresh(Future<void> Function() onRefresh) => () {
      Feel.threshold();
      return onRefresh();
    };

ValueChanged<bool>? feelToggle(ValueChanged<bool>? onChanged) => onChanged == null
    ? null
    : (value) {
        Feel.toggle(value);
        onChanged(value);
      };

/// dsh-Go's haptic grammar, playing the nearest Flutter feedback for each beat.
abstract final class Feel {
  static const _hapticsKey = 'feel.haptics';
  static const _streamKey = 'feel.stream_haptics';
  static const _strengthKey = 'feel.strength';

  static const streamGap = Duration(milliseconds: 90);
  static const breakGap = Duration(milliseconds: 45);
  static const detentGap = Duration(milliseconds: 35);
  static const finishedOnce = Duration(seconds: 5);

  static const _channel = MethodChannel('oc_pocket/feel');
  static final prefs = ValueNotifier(const FeelPrefs());
  static final _fineMotor = ValueNotifier(true);
  static bool _nativeHaptics = false;
  static final _beatsToCome = <Timer>[];
  static AppLifecycleListener? _lifecycle;
  static DateTime? _lastDetent;
  static DateTime? _lastTexture;
  static final _finishedAt = <Object, DateTime>{};
  static int _asked = 0;

  static Future<void> load() async {
    _lifecycle ??= AppLifecycleListener(onHide: _stopPending, onPause: _stopPending);
    try {
      final stored = await SharedPreferences.getInstance();
      final rawStrength = stored.get(_strengthKey);
      prefs.value = FeelPrefs(
        haptics: stored.getBool(_hapticsKey) ?? true,
        streamHaptics: stored.getBool(_streamKey) ?? true,
        strength: rawStrength is num ? rawStrength.toDouble().clamp(0.0, 1.0).toDouble() : 1,
      );
    } catch (_) {}
    try {
      final probe = await _channel.invokeMapMethod<String, Object?>('probe');
      _nativeHaptics = probe?['haptics'] == true;
      _fineMotor.value = _nativeHaptics &&
          (probe?['motor'] == 'composed' || probe?['motor'] == 'tuned' || probe?['motor'] == 'amplitude');
      if (_nativeHaptics) {
        await _channel.invokeMethod<void>('patterns', {
          for (final h in Haptic.values) h.name: [for (final b in h.beats) b.wire],
        });
        await _channel.invokeMethod<void>('strength', prefs.value.strength);
      }
    } on MissingPluginException {
      _nativeHaptics = false;
    } catch (_) {
      _nativeHaptics = false;
    }
  }

  static Future<void> set(FeelPrefs value) async {
    final next = value.copyWith();
    if (!next.haptics) _cancelTimedBeats();
    prefs.value = next;
    unawaited(_pushStrength(next.strength));
    try {
      final stored = await SharedPreferences.getInstance();
      await stored.setBool(_hapticsKey, next.haptics);
      await stored.setBool(_streamKey, next.streamHaptics);
      await stored.setDouble(_strengthKey, next.strength);
    } catch (_) {}
  }

  static void previewStrength(double strength) {
    prefs.value = prefs.value.copyWith(strength: strength);
    unawaited(_pushStrength(prefs.value.strength));
  }

  static Future<void> _pushStrength(double strength) async {
    if (!_nativeHaptics) return;
    try {
      await _channel.invokeMethod<void>('strength', strength);
    } catch (_) {}
  }

  static void tick() => haptic(Haptic.tick);
  static void tap() => haptic(Haptic.tap);
  static void press() => haptic(Haptic.press);
  static void thud() => haptic(Haptic.thud);
  static void threshold() => haptic(Haptic.threshold);
  static void send() => haptic(Haptic.send);
  static void stopped() => haptic(Haptic.stopped);
  static void toggle(bool on) => haptic(on ? Haptic.on : Haptic.off);

  static void detent() {
    final now = DateTime.now();
    final last = _lastDetent;
    if (last != null && now.difference(last) < detentGap) return;
    _lastDetent = now;
    haptic(Haptic.detent);
  }

  static void unlessFelt(VoidCallback handler, [Haptic kind = Haptic.tap]) {
    final asked = _asked;
    handler();
    if (_asked == asked) haptic(kind);
  }

  static void finished({Object? once}) {
    if (once != null) {
      final now = DateTime.now();
      _finishedAt.removeWhere((_, at) => now.difference(at) >= finishedOnce);
      if (_finishedAt.containsKey(once)) return;
      _finishedAt[once] = now;
    }
    haptic(Haptic.success);
  }

  static void moment(Haptic kind) => haptic(kind);

  static void stream([StreamBeat beat = StreamBeat.words]) => _texture(switch (beat) {
        StreamBeat.words => Haptic.stream,
        StreamBeat.paragraph => Haptic.streamBreak,
        StreamBeat.code => Haptic.streamCode,
      });

  static void feedStream(StreamTexture texture, String text) {
    final beat = texture.next(text);
    if (beat != null) stream(beat);
  }

  static void tool({bool? ok}) => _texture(switch (ok) {
        null => Haptic.toolStart,
        true => Haptic.toolDone,
        false => Haptic.toolFail,
      });

  static void _texture(Haptic kind) {
    if (!prefs.value.streamHaptics) return;
    final now = DateTime.now();
    final last = _lastTexture;
    final gap = kind == Haptic.stream || kind == Haptic.streamCode ? streamGap : breakGap;
    if (last != null && now.difference(last) < gap) return;
    _lastTexture = now;
    haptic(kind);
  }

  static ValueListenable<bool> get fineMotor => _fineMotor;

  static void haptic(Haptic kind) {
    _asked++;
    final settings = prefs.value;
    if (!settings.haptics || !_inFront || settings.strength <= 0) return;
    if (kind.isFine && !_fineMotor.value) return;
    if (_nativeHaptics) {
      unawaited(_channel.invokeMethod<void>('haptic', {
        'name': kind.name,
        'strength': settings.strength,
      }).catchError((Object _) {}));
      return;
    }
    final taps = [
      for (final beat in kind.beats)
        if (beat.swell == 0) beat,
    ];
    if (taps.isEmpty) return;
    for (final beat in taps) {
      if (beat.at == 0) {
        _flutterBeat(beat);
      } else {
        late final Timer timer;
        timer = Timer(Duration(milliseconds: beat.at), () {
          _beatsToCome.remove(timer);
          if (_inFront && prefs.value.haptics) _flutterBeat(beat);
        });
        _beatsToCome.add(timer);
      }
    }
  }

  static void _flutterBeat(Beat beat) => unawaited(switch (beat.intensity * prefs.value.strength) {
        < .42 => HapticFeedback.selectionClick(),
        < .62 => HapticFeedback.lightImpact(),
        < .85 => HapticFeedback.mediumImpact(),
        _ => HapticFeedback.heavyImpact(),
      });

  static void _cancelTimedBeats() {
    for (final timer in _beatsToCome) {
      timer.cancel();
    }
    _beatsToCome.clear();
  }

  static void _stopPending() {
    _cancelTimedBeats();
    if (_nativeHaptics) {
      unawaited(_channel.invokeMethod<void>('stopPending').catchError((Object _) {}));
    }
  }

  static bool get _inFront => switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed => true,
        _ => false,
      };

  @visibleForTesting
  static void reset() {
    prefs.value = const FeelPrefs();
    _nativeHaptics = false;
    _fineMotor.value = true;
    _lastDetent = null;
    _lastTexture = null;
    _finishedAt.clear();
    _cancelTimedBeats();
  }
}
