import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../runtime/local_runtime.dart';
import '../runtime/rootfs_backup.dart';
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

class BackupController extends Notifier<BackupProgress> {
  StreamSubscription<Map<String, dynamic>>? _events;

  @override
  BackupProgress build() {
    _events = BackupBridge.events().listen(_onEvent, onError: (_) {});
    ref.onDispose(() => _events?.cancel());
    return const BackupProgress();
  }

  void _onEvent(Map<String, dynamic> event) {
    if (state.stage != 'restore') return;
    final stage = event['stage']?.toString();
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

  Future<String?> backup() async {
    if (state.busy) return null;
    final bridge = LocalRuntimeBridge();
    Map<String, dynamic> status;
    try {
      status = await bridge.status();
    } catch (e) {
      throw BackupException('status_failed', '$e');
    }
    if (status['rootfsReady'] != true) {
      throw const BackupException('not_ready');
    }
    final nativePhase = status['phase']?.toString() ?? '';
    if (nativePhase == 'extracting' ||
        nativePhase == 'starting' ||
        (status['alive'] == true && nativePhase != 'ready')) {
      throw const BackupException('runtime_busy');
    }
    final appLocal = ref.read(serverProvider).mode == ServerMode.local;
    final wasRunning = nativePhase == 'ready';
    state = const BackupProgress(stage: 'backup', total: 1);
    File? temp;
    var restarted = false;
    try {
      if (wasRunning) await _stopRuntime(bridge, appLocal);
      final paths = await BackupBridge.paths();
      final filesDir = paths['filesDir'];
      final cacheDir = paths['cacheDir'];
      if (filesDir == null || cacheDir == null) throw const BackupException('paths_failed');
      final root = Directory('$filesDir/runtime/rootfs');
      if (!root.existsSync()) throw const BackupException('not_ready');
      var runtimeVersion = 'oc-pocket-rootfs-v1';
      try {
        final marker = File('${root.path}/.oc_pocket_rootfs');
        if (marker.existsSync()) {
          final value = marker.readAsStringSync().trim();
          if (value.isNotEmpty) runtimeVersion = value;
        }
      } catch (_) {}
      try {
        temp = await RootfsBackup(root).create(
          cache: Directory(cacheDir),
          runtimeVersion: runtimeVersion,
          opencodeVersion: ref.read(serverProvider).version,
          onProgress: (done, total) {
            if (state.stage == 'backup') state = state.copyWith(done: done, total: total);
          },
        );
      } on FileSystemException catch (e) {
        throw BackupException('backup_failed', e.message);
      }
      if (wasRunning) {
        restarted = true;
        unawaited(_startLocal(bridge, appLocal));
      }
      if (!temp.existsSync()) throw const BackupException('backup_failed');
      state = const BackupProgress(stage: 'saving');
      final savedName = await BackupBridge.exportImage(temp.path, temp.uri.pathSegments.last);
      state = const BackupProgress();
      return savedName;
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
      try {
        await temp?.delete();
      } catch (_) {}
      if (state.busy) state = const BackupProgress();
    }
  }

  Future<void> restore(String uri, {required bool autoStart}) async {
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
      await bridge.restoreRootfsUri(uri);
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
