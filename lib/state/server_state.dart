import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/opencode_api.dart';
import '../debug/diag.dart';
import '../runtime/local_runtime.dart';

enum ServerMode { local, remote }

class ServerState {
  const ServerState({
    this.ready = false,
    this.loading = false,
    this.mode = ServerMode.local,
    this.phase = 'idle',
    this.message = '',
    this.error,
    this.api,
    this.version,
    this.remoteUrl = '',
    this.password = '',
    this.logs = const [],
    this.localAvailable = true,
    this.progress = 0,
  });

  final bool ready;
  final bool loading;
  final ServerMode mode;
  final String phase;
  final String message;
  final String? error;
  final OcApi? api;
  final String? version;
  final String remoteUrl;
  final String password;
  final List<String> logs;
  final bool localAvailable;
  final double progress;

  ServerState copyWith({
    bool? ready,
    bool? loading,
    ServerMode? mode,
    String? phase,
    String? message,
    String? error,
    bool clearError = false,
    OcApi? api,
    bool clearApi = false,
    String? version,
    String? remoteUrl,
    String? password,
    List<String>? logs,
    bool? localAvailable,
    double? progress,
  }) =>
      ServerState(
        ready: ready ?? this.ready,
        loading: loading ?? this.loading,
        mode: mode ?? this.mode,
        phase: phase ?? this.phase,
        message: message ?? this.message,
        error: clearError ? null : (error ?? this.error),
        api: clearApi ? null : (api ?? this.api),
        version: version ?? this.version,
        remoteUrl: remoteUrl ?? this.remoteUrl,
        password: password ?? this.password,
        logs: logs ?? this.logs,
        localAvailable: localAvailable ?? this.localAvailable,
        progress: progress ?? this.progress,
      );
}

class ServerController extends Notifier<ServerState> {
  final _secure = const FlutterSecureStorage();
  final _bridge = LocalRuntimeBridge();
  StreamSubscription<String>? _logSub;
  Timer? _poll;
  bool _logsAttached = false;
  bool _connectingRemote = false;

  @override
  ServerState build() {
    ref.onDispose(() {
      _poll?.cancel();
      _logSub?.cancel();
    });
    Future.microtask(_restore);
    return const ServerState();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final mode = prefs.getString('server.mode') == 'remote' ? ServerMode.remote : ServerMode.local;
      final url = prefs.getString('server.remoteUrl') ?? '';
      var password = '';
      try {
        password = await _secure.read(key: 'server.password') ?? '';
      } catch (_) {}
      if (!state.ready && !state.loading) {
        ocLog('server', 'restore mode=${mode.name} url=$url');
        state = state.copyWith(mode: mode, remoteUrl: url, password: password);
        if (mode == ServerMode.remote && url.isNotEmpty) {
          unawaited(connectRemote(url, password, persist: false));
        } else if (mode == ServerMode.local) {
          unawaited(refreshLocalStatus());
        }
      }
    } catch (_) {}
  }

  Future<void> _attachLogs() async {
    if (_logsAttached) return;
    _logsAttached = true;
    try {
      _logSub = _bridge.logs().listen((line) {
        final logs = [...state.logs, line];
        if (logs.length > 400) logs.removeRange(0, logs.length - 400);
        state = state.copyWith(logs: logs);
      }, onError: (Object e) {
        ocLog('server', 'runtime log stream error: $e');
      });
    } catch (_) {
      _logsAttached = false;
    }
  }

  Future<void> refreshLocalStatus() async {
    if (state.loading || state.ready) return;
    try {
      final raw = await _bridge.status();
      final phase = raw['phase']?.toString() ?? 'idle';
      final progress = (raw['progress'] as num?)?.toDouble();
      if (phase != 'ready' && phase != 'failed' && phase != 'stopped') {
        state = state.copyWith(
          phase: phase,
          message: raw['message']?.toString() ?? '',
          progress: progress,
        );
      }
      if (phase == 'ready') {
        final url = 'http://127.0.0.1:${raw['port'] ?? 4097}';
        await connectRemote(url, '', mode: ServerMode.local, persist: false);
      }
    } catch (_) {}
  }

  Future<void> connectLocal() async {
    if (state.loading || state.ready) return;
    ocLog('server', 'connectLocal requested');
    state = state.copyWith(
      loading: true,
      mode: ServerMode.local,
      phase: 'extracting',
      message: 'Preparing local Ubuntu container',
      clearError: true,
      clearApi: true,
      ready: false,
      logs: const [],
      progress: 0,
    );
    await _attachLogs();
    try {
      await _bridge.start();
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(milliseconds: 800), (_) => _pollLocal());
      unawaited(_pollLocal());
    } catch (e) {
      ocLog('server', 'connectLocal bridge.start failed: $e');
      state = state.copyWith(
        loading: false,
        ready: false,
        phase: 'failed',
        error: 'Local runtime unavailable: $e',
      );
    }
  }

  Future<void> _pollLocal() async {
    try {
      final raw = await _bridge.status();
      final phase = raw['phase']?.toString() ?? 'idle';
      final message = raw['message']?.toString() ?? '';
      final progress = (raw['progress'] as num?)?.toDouble();
      if (phase != state.phase || message != state.message) {
        ocLog('server', 'pollLocal phase=$phase message=$message');
      }
      if (phase == 'ready') {
        _poll?.cancel();
        final url = 'http://127.0.0.1:${raw['port'] ?? 4097}';
        await connectRemote(url, '', mode: ServerMode.local, persist: true);
      } else if (phase == 'failed') {
        _poll?.cancel();
        ocLog('server', 'local runtime failed: ${raw['error']}');
        state = state.copyWith(
          loading: false,
          ready: false,
          phase: phase,
          message: message,
          error: raw['error']?.toString() ?? 'Local runtime failed to start',
        );
      } else if (phase == 'stopped' && state.phase != 'stopped') {
        state = state.copyWith(phase: phase, message: message, progress: progress);
      } else {
        state = state.copyWith(phase: phase, message: message, progress: progress);
      }
    } catch (e) {
      _poll?.cancel();
      ocLog('server', 'pollLocal error: $e');
      state = state.copyWith(loading: false, phase: 'failed', error: 'Status failed: $e');
    }
  }

  Future<void> connectRemote(String input, String password,
      {bool persist = true, ServerMode? mode}) async {
    var url = input.trim();
    if (url.isEmpty) {
      state = state.copyWith(error: 'Server URL is empty');
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) url = 'http://$url';
    url = url.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      state = state.copyWith(error: 'Invalid server URL');
      return;
    }
    if (_connectingRemote) return;
    _connectingRemote = true;
    final targetMode = mode ?? ServerMode.remote;
    state = state.copyWith(
      loading: true,
      mode: targetMode,
      remoteUrl: url,
      password: password,
      clearError: true,
      progress: targetMode == ServerMode.remote ? 0 : state.progress,
    );
    ocLog('server', 'connectRemote url=$url mode=${(mode ?? ServerMode.remote).name} hasPassword=${password.isNotEmpty}');
    final api = OcApi(base: uri, password: password);
    try {
      final healthStart = DateTime.now();
      final health = await api.health().timeout(const Duration(seconds: 12));
      ocLog('server', 'health ok in ${DateTime.now().difference(healthStart).inMilliseconds}ms: $health');
      if (health['healthy'] != true) throw OcApiException('Server is not healthy');
      await api.migrateLegacyVisionConfig();
      final old = state.api;
      if (old != null && old != api) old.close();
      state = state.copyWith(
        loading: false,
        ready: true,
        phase: 'ready',
        api: api,
        version: health['version']?.toString(),
        message: mode == ServerMode.local ? 'Local Ubuntu container' : 'Connected',
        clearError: true,
        progress: 1,
      );
      if (persist) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('server.mode', state.mode == ServerMode.remote ? 'remote' : 'local');
        if (state.mode == ServerMode.remote) {
          await prefs.setString('server.remoteUrl', url);
          try {
            await _secure.write(key: 'server.password', value: password);
          } catch (_) {}
        }
        await prefs.setBool('launch.onboarded', true);
      }
      _connectingRemote = false;
    } catch (e) {
      _connectingRemote = false;
      ocLog('server', 'connectRemote failed: $e');
      api.close();
      state = state.copyWith(
        loading: false,
        ready: false,
        phase: 'failed',
        error: e is OcApiException ? e.message : 'Connection failed: $e',
      );
    }
  }

  Future<void> disconnect() async {
    ocLog('server', 'disconnect');
    _poll?.cancel();
    state.api?.close();
    if (state.mode == ServerMode.local) {
      try {
        await _bridge.stop();
      } catch (_) {}
    }
    state = state.copyWith(ready: false, phase: 'idle', clearApi: true, message: '', version: null, progress: 0);
  }

  Future<void> stopLocal() async {
    try {
      await _bridge.stop();
    } catch (_) {}
    _poll?.cancel();
    state.api?.close();
    state = state.copyWith(ready: false, phase: 'stopped', clearApi: true, message: 'Local container stopped', progress: 0);
  }

  Future<void> retryLocal() => connectLocal();
}

final serverProvider = NotifierProvider<ServerController, ServerState>(ServerController.new);
