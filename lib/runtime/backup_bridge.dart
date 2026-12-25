import 'dart:convert';

import 'package:flutter/services.dart';

const kBackupFolderName = 'oc-pocket-backups';
const kBackupRemotePath = '/oc-pocket-backups';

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
    this.path = kBackupRemotePath,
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

  String get historyKey =>
      '${protocol.name}|${host.trim().toLowerCase()}|$port|${username.trim()}';

  factory RemoteBackupConfig.fromMap(Map<String, dynamic> map) {
    final protocolName = map['protocol']?.toString().trim().toLowerCase() ?? '';
    final protocol = RemoteBackupProtocol.values.firstWhere(
      (item) => item.name == protocolName,
      orElse: () => RemoteBackupProtocol.ftp,
    );
    final defaultPort = protocol == RemoteBackupProtocol.webdav ? 443 : 21;
    return RemoteBackupConfig(
      protocol: protocol,
      host: map['host']?.toString().trim() ?? '',
      port: (map['port'] as num?)?.toInt() ?? int.tryParse(map['port']?.toString() ?? '') ?? defaultPort,
      path: kBackupRemotePath,
      username: map['username']?.toString() ?? '',
      password: map['password']?.toString() ?? '',
      insecure: map['insecure'] == true || map['insecure']?.toString() == 'true',
    );
  }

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
        path: kBackupRemotePath,
        username: username ?? this.username,
        password: password ?? this.password,
        insecure: insecure ?? this.insecure,
      );

  Map<String, dynamic> toMap() => {
        'protocol': protocol.name,
        'host': host.trim(),
        'port': port,
        'path': kBackupRemotePath,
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

class BackupReceiveInfo {
  const BackupReceiveInfo({
    required this.token,
    required this.username,
    required this.endpoints,
    this.port = 0,
  });

  final String token;
  final String username;
  final List<String> endpoints;
  final int port;

  static BackupReceiveInfo? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw.trim());
      if (decoded is! Map) return null;
      if (decoded['kind']?.toString() != 'andoc-receive' || decoded['v'] != 1) return null;
      final token = decoded['token']?.toString().trim() ?? '';
      final endpoints = (decoded['endpoints'] as List?)
              ?.map((item) => item.toString().trim())
              .where((item) => item.isNotEmpty)
              .toList() ??
          const <String>[];
      if (token.isEmpty || endpoints.isEmpty) return null;
      final username = decoded['username']?.toString().trim() ?? '';
      return BackupReceiveInfo(
        token: token,
        username: username.isEmpty ? 'andoc' : username,
        endpoints: endpoints,
        port: (decoded['port'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  String toQrData() => jsonEncode({
        'v': 1,
        'kind': 'andoc-receive',
        'username': username,
        'token': token,
        'port': port,
        'endpoints': endpoints,
      });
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

  static Future<Map<String, dynamic>> deviceInfo() async {
    final raw = await _channel.invokeMethod<Map>('deviceInfo');
    return (raw ?? const {}).cast<String, dynamic>();
  }

  static Future<Map<String, dynamic>> startReceiveServer() async {
    final raw = await _channel.invokeMethod<Map>('startReceiveServer');
    return (raw ?? const {}).cast<String, dynamic>();
  }

  static Future<void> stopReceiveServer() => _channel.invokeMethod<void>('stopReceiveServer');

  static Future<Map<String, dynamic>> selectReceiveEndpoint({
    required List<String> endpoints,
    required String username,
    required String password,
  }) async {
    final raw = await _channel.invokeMethod<Map>('selectReceiveEndpoint', {
      'endpoints': endpoints,
      'username': username,
      'password': password,
    });
    return (raw ?? const {}).cast<String, dynamic>();
  }

  static Stream<Map<String, dynamic>> events() =>
      _events.receiveBroadcastStream().where((event) => event is Map).map((event) => (event as Map).cast<String, dynamic>());
}
