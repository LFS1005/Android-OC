import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _diagChannel = MethodChannel('oc_pocket/runtime');

final ValueNotifier<List<String>> appLogs = ValueNotifier<List<String>>([]);
bool _channelOk = true;

String _clock() {
  final now = DateTime.now();
  return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:'
      '${now.second.toString().padLeft(2, '0')}.${now.millisecond.toString().padLeft(3, '0')}';
}

void ocLog(String tag, Object? message) {
  final line = '${_clock()} [$tag] $message';
  final next = [...appLogs.value, line];
  if (next.length > 600) next.removeRange(0, next.length - 600);
  appLogs.value = next;
  if (_channelOk) {
    unawaited(_forwardToAndroid(line));
  }
}

Future<void> _forwardToAndroid(String line) async {
  try {
    await _diagChannel.invokeMethod<void>('log', line);
  } catch (_) {
    _channelOk = false;
  }
}

void clearAppLogs() => appLogs.value = <String>[];

Future<Map<String, dynamic>> runtimeDiagnostics() async {
  try {
    final raw = await _diagChannel.invokeMethod<Map>('diag');
    return (raw ?? const {}).cast<String, dynamic>();
  } catch (e) {
    return {'error': '$e'};
  }
}
