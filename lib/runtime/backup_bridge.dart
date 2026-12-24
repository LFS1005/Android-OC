import 'package:flutter/services.dart';

class BackupTarget {
  const BackupTarget({required this.uri, required this.name});

  final String uri;
  final String name;
}

enum RemoteBackupProtocol { ftp, ftps, webdav }

class RemoteBackupConfig {
  const RemoteBackupConfig({
    this.protocol = RemoteBackupProtocol.ftp,
    this.host = '',
    this.port = 21,
    this.path = '/oc-pocket-backups',
    this.username = '',
    this.password = '',
    this.insecure = false,
  });

  final RemoteBackupProtocol protocol;
  final String host;
  final int port;
  final String path;
  final String username;
  final String password;
  final bool insecure;

  bool get configured =>
      host.trim().isNotEmpty && path.trim().isNotEmpty && port > 0 && port < 65536;

  RemoteBackupConfig copyWith({
    RemoteBackupProtocol? protocol,
    String? host,
    int? port,
    String? path,
    String? username,
    String? password,
    bool? insecure,
  }) =>
      RemoteBackupConfig(
        protocol: protocol ?? this.protocol,
        host: host ?? this.host,
        port: port ?? this.port,
        path: path ?? this.path,
        username: username ?? this.username,
        password: password ?? this.password,
        insecure: insecure ?? this.insecure,
      );

  Map<String, dynamic> toMap() => {
        'protocol': protocol.name,
        'host': host.trim(),
        'port': port,
        'path': path.trim(),
        'username': username,
        'password': password,
        'insecure': insecure,
      };
}

class RemoteBackupFile {
  const RemoteBackupFile({required this.name, required this.size, required this.modified});

  final String name;
  final int size;
  final int modified;

  factory RemoteBackupFile.fromMap(Map<String, dynamic> map) => RemoteBackupFile(
        name: map['name']?.toString() ?? '',
        size: (map['size'] as num?)?.toInt() ?? 0,
        modified: (map['modified'] as num?)?.toInt() ?? 0,
      );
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
