import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/opencode_api.dart';
import '../debug/diag.dart';
import 'server_state.dart';

class EventHub with WidgetsBindingObserver {
  EventHub(this.api) {
    WidgetsBinding.instance.addObserver(this);
    _watchdog = Timer.periodic(const Duration(seconds: 3), (_) => _checkStale());
    _connect();
  }

  final OcApi api;
  final _controller = StreamController<Map<String, dynamic>>.broadcast();
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _retry;
  Timer? _watchdog;
  bool _closed = false;
  bool _listening = false;
  int _attempt = 0;
  DateTime _lastEventAt = DateTime.now();

  static const _staleAfter = Duration(seconds: 16);

  Stream<Map<String, dynamic>> get stream => _controller.stream;

  void _connect() {
    if (_closed) return;
    _retry?.cancel();
    _retry = null;
    ocLog('hub', 'connect SSE (attempt=$_attempt)');
    _lastEventAt = DateTime.now();
    _listening = true;
    _sub = api.events().listen(
      (event) {
        _attempt = 0;
        _lastEventAt = DateTime.now();
        if (!_controller.isClosed) _controller.add(event);
      },
      onError: (Object e) {
        ocLog('hub', 'SSE error: $e');
        _listening = false;
        _schedule();
      },
      onDone: () {
        ocLog('hub', 'SSE done');
        _listening = false;
        _schedule();
      },
      cancelOnError: true,
    );
  }

  void _schedule({bool immediate = false}) {
    if (_closed) return;
    _sub?.cancel();
    _sub = null;
    _listening = false;
    if (immediate) {
      _attempt = 0;
      _retry?.cancel();
      _retry = Timer(Duration.zero, _connect);
      return;
    }
    _attempt = _attempt >= 4 ? 4 : _attempt + 1;
    final delay = Duration(seconds: 1 << (_attempt - 1));
    ocLog('hub', 'reconnect in ${delay.inSeconds}s');
    _retry?.cancel();
    _retry = Timer(delay, _connect);
  }

  void _checkStale() {
    if (_closed || !_listening) return;
    final silent = DateTime.now().difference(_lastEventAt);
    if (silent > _staleAfter) {
      ocLog('hub', 'SSE silent ${silent.inSeconds}s, reconnecting');
      _schedule(immediate: true);
    }
  }

  void ensureFresh() {
    if (_closed) return;
    if (!_listening || DateTime.now().difference(_lastEventAt) > const Duration(seconds: 12)) {
      ocLog('hub', 'SSE stale on demand, reconnecting');
      _schedule(immediate: true);
    }
  }

  void reconnect() {
    if (_closed) return;
    ocLog('hub', 'manual reconnect');
    _schedule(immediate: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_listening || DateTime.now().difference(_lastEventAt) > const Duration(seconds: 3)) {
        ocLog('hub', 'resumed after silence, reconnecting');
        _schedule(immediate: true);
      }
    }
  }

  Future<void> dispose() async {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    _watchdog?.cancel();
    _watchdog = null;
    await _sub?.cancel();
    _sub = null;
    await _controller.close();
  }
}

final eventHubProvider = Provider.autoDispose<EventHub>((ref) {
  final api = ref.watch(serverProvider.select((s) => s.api));
  if (api == null) throw StateError('Not connected');
  final hub = EventHub(api);
  ref.onDispose(hub.dispose);
  return hub;
});

final apiProvider = Provider.autoDispose<OcApi?>((ref) => ref.watch(serverProvider.select((s) => s.api)));
