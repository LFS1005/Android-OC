import 'dart:async';

import 'package:flutter/services.dart';

class LocalRuntimeBridge {
  static const _methods = MethodChannel('oc_pocket/runtime');
  static const _events = EventChannel('oc_pocket/runtime_logs');
  static const _terminalEvents = EventChannel('oc_pocket/terminal');

  Future<Map<String, dynamic>> status() async {
    final raw = await _methods.invokeMethod<Map>('status');
    return (raw ?? const {}).cast<String, dynamic>();
  }

  Future<void> start() => _methods.invokeMethod<void>('start');

  Future<void> stop() => _methods.invokeMethod<void>('stop');

  Future<void> restoreRootfsUri(String uri) =>
      _methods.invokeMethod<void>('restoreRootfs', {'uri': uri});

  Future<void> backupRootfsUri(String uri, {String opencodeVersion = ''}) =>
      _methods.invokeMethod<void>('backupRootfs', {'uri': uri, 'opencodeVersion': opencodeVersion});

  Stream<String> logs() => _events.receiveBroadcastStream().map((e) => '$e');

  Future<void> exec(String command) => _methods.invokeMethod<void>('exec', command);

  Future<void> stopExec() => _methods.invokeMethod<void>('execStop');

  Stream<String> terminalEvents() => _terminalEvents.receiveBroadcastStream().map((e) => '$e');
}

class RuntimeUnsupported implements Exception {
  @override
  String toString() => 'Local Ubuntu runtime is only available on arm64 Android';
}
