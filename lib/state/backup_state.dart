import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../runtime/backup_bridge.dart';
import '../runtime/local_runtime.dart';
import 'server_state.dart';

class BackupProgress {
  const BackupProgress({this.stage, this.done = 0, this.total = 0});

  final String? stage;
  final int done;
  final int total;

  bool get busy => stage != null;

  double? get fraction => total > 0 ? (done / total).clamp(0.0, 1.0).toDouble() : null;

  BackupProgress copyWith({String? stage, int? done, int? total}) =>
      BackupProgress(stage: stage ?? this.stage, done: done ?? this.done, total: total ?? this.total);
}

class BackupException implements Exception {
  const BackupException(this.code, [this.detail]);

  final String code;
  final String? detail;

  @override
  String toString() => detail == null || detail!.isEmpty ? code : '$code: $detail';
}

class RemoteBackupConfigController extends Notifier<RemoteBackupConfig> {
  final _secure = const FlutterSecureStorage();

  @override
  RemoteBackupConfig build() {
    Future.microtask(_load);
    return const RemoteBackupConfig();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final protocolName = prefs.getString('backup.remote.protocol');
      final protocol = RemoteBackupProtocol.values.firstWhere(
        (item) => item.name == protocolName,
        orElse: () => RemoteBackupProtocol.ftp,
      );
      var password = '';
      try {
        password = await _secure.read(key: 'backup.remote.password') ?? '';
      } catch (_) {}
      final defaultPort = protocol == RemoteBackupProtocol.webdav ? 443 : 21;
      state = RemoteBackupConfig(
        protocol: protocol,
        host: prefs.getString('backup.remote.host') ?? '',
        port: prefs.getInt('backup.remote.port') ?? defaultPort,
        path: kBackupRemotePath,
        username: prefs.getString('backup.remote.username') ?? '',
        password: password,
        insecure: prefs.getBool('backup.remote.insecure') ?? false,
      );
    } catch (_) {}
  }

  Future<void> save(RemoteBackupConfig config) async {
    final saved = config.copyWith(path: kBackupRemotePath);
    state = saved;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('backup.remote.protocol', saved.protocol.name);
      await prefs.setString('backup.remote.host', saved.host.trim());
      await prefs.setInt('backup.remote.port', saved.port);
      await prefs.setString('backup.remote.path', kBackupRemotePath);
      await prefs.setString('backup.remote.username', saved.username);
      await prefs.setBool('backup.remote.insecure', saved.insecure);
    } catch (_) {}
    try {
      await _secure.write(key: 'backup.remote.password', value: saved.password);
    } catch (_) {}
    try {
      await ref.read(remoteBackupHistoryProvider.notifier).remember(saved);
    } catch (_) {}
  }
}

final remoteBackupConfigProvider =
    NotifierProvider<RemoteBackupConfigController, RemoteBackupConfig>(RemoteBackupConfigController.new);

class RemoteBackupHistoryController extends Notifier<List<RemoteBackupConfig>> {
  static const _historyKey = 'backup.remote.history';
  final _secure = const FlutterSecureStorage();

  @override
  List<RemoteBackupConfig> build() {
    Future.microtask(_load);
    return const [];
  }

  Future<void> _load() async {
    final loaded = <RemoteBackupConfig>[];
    try {
      final raw = await _secure.read(key: _historyKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final config = RemoteBackupConfig.fromMap(item.cast<String, dynamic>());
              if (config.configured) loaded.add(config);
            }
          }
        }
      }
    } catch (_) {}
    if (loaded.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final protocolName = prefs.getString('backup.remote.protocol');
        final protocol = RemoteBackupProtocol.values.firstWhere(
          (item) => item.name == protocolName,
          orElse: () => RemoteBackupProtocol.ftp,
        );
        var password = '';
        try {
          password = await _secure.read(key: 'backup.remote.password') ?? '';
        } catch (_) {}
        final current = RemoteBackupConfig(
          protocol: protocol,
          host: prefs.getString('backup.remote.host') ?? '',
          port: prefs.getInt('backup.remote.port') ?? (protocol == RemoteBackupProtocol.webdav ? 443 : 21),
          path: kBackupRemotePath,
          username: prefs.getString('backup.remote.username') ?? '',
          password: password,
          insecure: prefs.getBool('backup.remote.insecure') ?? false,
        );
        if (current.configured) loaded.add(current);
      } catch (_) {}
    }
    _setState(loaded);
  }

  void _setState(List<RemoteBackupConfig> list) {
    final unique = <String, RemoteBackupConfig>{};
    for (final config in list) {
      if (config.configured) unique.putIfAbsent(config.historyKey, () => config);
    }
    state = unique.values.take(12).toList();
  }

  Future<void> remember(RemoteBackupConfig config) async {
    if (!config.configured) return;
    final normalized = config.copyWith(path: kBackupRemotePath);
    _setState([
      normalized,
      ...state.where((item) => item.historyKey != normalized.historyKey),
    ]);
    await _persist();
  }

  Future<void> remove(RemoteBackupConfig config) async {
    state = state.where((item) => item.historyKey != config.historyKey).toList();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      await _secure.write(
        key: _historyKey,
        value: jsonEncode(state.map((config) => config.toMap()).toList()),
      );
    } catch (_) {}
  }
}

final remoteBackupHistoryProvider =
    NotifierProvider<RemoteBackupHistoryController, List<RemoteBackupConfig>>(RemoteBackupHistoryController.new);

class BackupController extends Notifier<BackupProgress> {
  StreamSubscription<Map<String, dynamic>>? _events;

  @override
  BackupProgress build() {
    _events = BackupBridge.events().listen(_onEvent, onError: (_) {});
    ref.onDispose(() => _events?.cancel());
    return const BackupProgress();
  }

  void _onEvent(Map<String, dynamic> event) {
    final stage = event['stage']?.toString();
    if (state.stage == 'restore') {
      if (stage == 'preparing') {
        state = state.copyWith(done: 0, total: 0);
      } else if (stage == 'extract') {
        state = state.copyWith(
          done: (event['done'] as num?)?.toInt() ?? 0,
          total: (event['total'] as num?)?.toInt() ?? 0,
        );
      } else if (stage == 'swap') {
        final total = (event['total'] as num?)?.toInt() ?? state.total;
        state = state.copyWith(done: total, total: total);
      }
    } else if (state.stage == 'backup' && stage == 'backup') {
      state = state.copyWith(
        done: (event['done'] as num?)?.toInt() ?? 0,
        total: (event['total'] as num?)?.toInt() ?? 0,
      );
    }
  }

  Future<String?> pickImage() async {
    try {
      return await BackupBridge.pickImage();
    } on PlatformException catch (e) {
      throw BackupException(e.code, e.message);
    } on MissingPluginException {
      throw const BackupException('unavailable');
    }
  }

  void _checkBackupStatus(Map<String, dynamic> status) {
    if (status['rootfsReady'] != true) {
      throw const BackupException('not_ready');
    }
    final phase = status['phase']?.toString() ?? '';
    if (phase == 'extracting' ||
        phase == 'starting' ||
        (status['alive'] == true && phase != 'ready')) {
      throw const BackupException('runtime_busy');
    }
  }

  static String _safeNamePart(String raw) {
    var value = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '').replaceAll(RegExp(r'\s+'), '-');
    value = value.replaceAll(RegExp(r'-+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return value;
  }

  Future<String> newBackupName() async {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${now.year}${two(now.month)}${two(now.day)}';
    var device = '';
    var suffix = '';
    try {
      final info = await BackupBridge.deviceInfo();
      device = _safeNamePart(info['device']?.toString() ?? '');
      suffix = (info['androidIdSuffix']?.toString() ?? '').replaceAll(RegExp(r'[^0-9A-Za-z]'), '');
    } catch (_) {}
    if (device.isEmpty) device = 'Android';
    if (suffix.isEmpty) suffix = '0000';
    if (suffix.length > 4) suffix = suffix.substring(suffix.length - 4);
    return 'OCbk-$device-$date-$suffix.img';
  }

  Future<BackupTarget?> pickSaveTarget() async {
    Map<String, dynamic> status;
    try {
      status = await LocalRuntimeBridge().status();
    } catch (e) {
      throw BackupException('status_failed', '$e');
    }
    _checkBackupStatus(status);
    try {
      return await BackupBridge.pickSaveTarget(await newBackupName());
    } on PlatformException catch (e) {
      throw BackupException(e.code, e.message);
    } on MissingPluginException {
      throw const BackupException('unavailable');
    }
  }

  Future<String?> backup(BackupTarget target) => _backup(
        target.name,
        (bridge, version) => bridge.backupRootfsUri(target.uri, opencodeVersion: version),
      );

  Future<String?> backupRemote(RemoteBackupConfig config, String name) => _backup(
        name,
        (bridge, version) => bridge.backupRootfsRemote(config, name, opencodeVersion: version),
      );

  Future<String?> backupLocal(String name) => _backup(
        name,
        (bridge, version) => bridge.backupRootfsLocal(name, opencodeVersion: version),
      );

  Future<List<RemoteBackupFile>> listLocalImages() async {
    try {
      return await LocalRuntimeBridge().listLocalBackups();
    } on PlatformException catch (e) {
      throw BackupException(e.code, e.message);
    } on MissingPluginException {
      throw const BackupException('unavailable');
    } catch (e) {
      throw BackupException('local_failed', '$e');
    }
  }

  Future<Map<String, dynamic>> selectClientEndpoint(BackupReceiveInfo info) async {
    try {
      return await BackupBridge.selectReceiveEndpoint(
        endpoints: info.endpoints,
        username: info.username,
        password: info.token,
      );
    } on PlatformException catch (e) {
      throw BackupException(e.code, e.message);
    } on MissingPluginException {
      throw const BackupException('unavailable');
    } catch (e) {
      throw BackupException('remote_failed', '$e');
    }
  }

  Future<String?> backupToClient(BackupReceiveInfo info, String name) async {
    final selected = await selectClientEndpoint(info);
    final host = selected['host']?.toString() ?? '';
    final port = (selected['port'] as num?)?.toInt() ?? 0;
    if (host.isEmpty || port <= 0 || port > 65535) {
      throw const BackupException('no_endpoint');
    }
    final config = RemoteBackupConfig(
      protocol: RemoteBackupProtocol.ftp,
      host: host,
      port: port,
      path: kBackupRemotePath,
      username: info.username,
      password: info.token,
    );
    return backupRemote(config, name);
  }

  Future<String?> _backup(
    String name,
    Future<void> Function(LocalRuntimeBridge bridge, String version) perform,
  ) async {
    if (state.busy) return null;
    final bridge = LocalRuntimeBridge();
    Map<String, dynamic> status;
    try {
      status = await bridge.status();
    } catch (e) {
      throw BackupException('status_failed', '$e');
    }
    _checkBackupStatus(status);
    final nativePhase = status['phase']?.toString() ?? '';
    final appLocal = ref.read(serverProvider).mode == ServerMode.local;
    final wasRunning = nativePhase == 'ready';
    var restarted = false;
    state = const BackupProgress(stage: 'backup');
    try {
      if (wasRunning) await _stopRuntime(bridge, appLocal);
      if (state.stage != 'backup') state = const BackupProgress(stage: 'backup');
      await perform(bridge, ref.read(serverProvider).version ?? '');
      state = const BackupProgress();
      if (wasRunning) {
        restarted = true;
        unawaited(_startLocal(bridge, appLocal));
      }
      return name;
    } on PlatformException catch (e) {
      if (wasRunning && !restarted) unawaited(_startLocal(bridge, appLocal));
      state = const BackupProgress();
      throw BackupException(e.code, e.message);
    } on MissingPluginException {
      if (wasRunning && !restarted) unawaited(_startLocal(bridge, appLocal));
      state = const BackupProgress();
      throw const BackupException('unavailable');
    } on BackupException {
      if (wasRunning && !restarted) unawaited(_startLocal(bridge, appLocal));
      state = const BackupProgress();
      rethrow;
    } catch (e) {
      if (wasRunning && !restarted) unawaited(_startLocal(bridge, appLocal));
      state = const BackupProgress();
      throw BackupException('backup_failed', '$e');
    } finally {
      if (state.busy) state = const BackupProgress();
    }
  }

  Future<void> restore(String uri, {required bool autoStart}) => _restore(
        (bridge) => bridge.restoreRootfsUri(uri),
        autoStart: autoStart,
      );

  Future<void> restoreRemote(RemoteBackupConfig config, String name, {required bool autoStart}) => _restore(
        (bridge) => bridge.restoreRootfsRemote(config, name),
        autoStart: autoStart,
      );

  Future<void> restoreLocal(String name, {required bool autoStart}) => _restore(
        (bridge) => bridge.restoreRootfsLocal(name),
        autoStart: autoStart,
      );

  Future<List<RemoteBackupFile>> listRemoteImages(RemoteBackupConfig config) async {
    try {
      return await LocalRuntimeBridge().listRemoteBackups(config);
    } on PlatformException catch (e) {
      throw BackupException(e.code, e.message);
    } on MissingPluginException {
      throw const BackupException('unavailable');
    } catch (e) {
      throw BackupException('remote_failed', '$e');
    }
  }

  Future<void> _restore(
    Future<void> Function(LocalRuntimeBridge bridge) perform, {
    required bool autoStart,
  }) async {
    if (state.busy) return;
    final bridge = LocalRuntimeBridge();
    Map<String, dynamic> status;
    try {
      status = await bridge.status();
    } catch (e) {
      throw BackupException('status_failed', '$e');
    }
    final nativePhase = status['phase']?.toString() ?? '';
    if (nativePhase == 'extracting' || nativePhase == 'starting') {
      throw const BackupException('runtime_busy');
    }
    final server = ref.read(serverProvider);
    final appLocal = server.mode == ServerMode.local;
    final wasRunning = nativePhase == 'ready';
    var restarted = false;
    state = const BackupProgress(stage: 'restore');
    try {
      if (wasRunning) await _stopRuntime(bridge, appLocal);
      if (state.stage != 'restore') state = const BackupProgress(stage: 'restore');
      await perform(bridge);
      if (autoStart || wasRunning) {
        restarted = true;
        await _startLocal(bridge, autoStart ? true : appLocal);
      }
      state = const BackupProgress();
    } on PlatformException catch (e) {
      if (wasRunning && !restarted) unawaited(_startLocal(bridge, appLocal));
      state = const BackupProgress();
      throw BackupException(e.code, e.message);
    } on MissingPluginException {
      if (wasRunning && !restarted) unawaited(_startLocal(bridge, appLocal));
      state = const BackupProgress();
      throw const BackupException('unavailable');
    } on BackupException {
      if (wasRunning && !restarted) unawaited(_startLocal(bridge, appLocal));
      state = const BackupProgress();
      rethrow;
    } catch (e) {
      if (wasRunning && !restarted) unawaited(_startLocal(bridge, appLocal));
      state = const BackupProgress();
      throw BackupException('restore_failed', '$e');
    } finally {
      if (state.busy) state = const BackupProgress();
    }
  }

  Future<void> _stopRuntime(LocalRuntimeBridge bridge, bool appLocal) async {
    if (appLocal) {
      await ref.read(serverProvider.notifier).stopLocal();
    } else {
      try {
        await bridge.stop();
      } catch (_) {}
    }
    for (var i = 0; i < 120; i++) {
      Map<String, dynamic> raw;
      try {
        raw = await bridge.status();
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      }
      final phase = raw['phase']?.toString() ?? '';
      if (phase == 'stopped' || phase == 'idle' || phase == 'failed') return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw const BackupException('stop_timeout');
  }

  Future<void> _startLocal(LocalRuntimeBridge bridge, bool appLocal) async {
    if (appLocal) {
      try {
        await ref.read(serverProvider.notifier).connectLocal();
      } catch (_) {}
    } else {
      try {
        await bridge.start();
      } catch (_) {}
    }
  }
}

final backupProvider = NotifierProvider<BackupController, BackupProgress>(BackupController.new);
