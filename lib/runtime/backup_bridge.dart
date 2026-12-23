import 'package:flutter/services.dart';

class BackupTarget {
  const BackupTarget({required this.uri, required this.name});

  final String uri;
  final String name;
}

class BackupBridge {
  static const _channel = MethodChannel('oc_pocket/backup');
  static const _events = EventChannel('oc_pocket/backup_events');

  static Future<String?> pickImage() => _channel.invokeMethod<String>('pickImage');

  static Future<BackupTarget?> pickSaveTarget(String name) async {
    final raw = await _channel.invokeMethod<Map>('pickSaveTarget', {'name': name});
    if (raw == null) return null;
    final map = raw.cast<String, dynamic>();
    final uri = map['uri']?.toString() ?? '';
    if (uri.isEmpty) return null;
    return BackupTarget(uri: uri, name: map['name']?.toString() ?? name);
  }

  static Stream<Map<String, dynamic>> events() =>
      _events.receiveBroadcastStream().where((event) => event is Map).map((event) => (event as Map).cast<String, dynamic>());
}
