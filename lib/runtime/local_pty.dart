import 'package:flutter/services.dart';

/// PTY-backed interactive shell bridge. Output arrives as raw byte chunks so
/// terminal escape sequences and partial UTF-8 sequences are preserved.
class LocalPtyBridge {
  static const _methods = MethodChannel('oc_pocket/pty');
  static const _events = EventChannel('oc_pocket/pty_events');

  Future<bool> start({required int cols, required int rows, String cwd = '/root'}) async {
    try {
      return await _methods.invokeMethod<bool>('start', {'cols': cols, 'rows': rows, 'cwd': cwd}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> write(String data) async {
    try {
      return await _methods.invokeMethod<bool>('write', {'data': data}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> resize(int cols, int rows) async {
    try {
      return await _methods.invokeMethod<bool>('resize', {'cols': cols, 'rows': rows}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _methods.invokeMethod<void>('stop');
    } catch (_) {}
  }

  Stream<Map<String, dynamic>> events() =>
      _events.receiveBroadcastStream().map((e) => Map<String, dynamic>.from(e as Map));
}
