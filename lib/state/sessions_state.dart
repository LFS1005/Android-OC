import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../api/opencode_api.dart';
import '../debug/diag.dart';
import 'event_hub.dart';

class SessionsState {
  const SessionsState({
    this.sessions = const [],
    this.statuses = const {},
    this.loading = false,
    this.creating = false,
    this.error,
  });

  final List<OcSession> sessions;
  final Map<String, String> statuses;
  final bool loading;
  final bool creating;
  final String? error;

  SessionsState copyWith({
    List<OcSession>? sessions,
    Map<String, String>? statuses,
    bool? loading,
    bool? creating,
    String? error,
    bool clearError = false,
  }) =>
      SessionsState(
        sessions: sessions ?? this.sessions,
        statuses: statuses ?? this.statuses,
        loading: loading ?? this.loading,
        creating: creating ?? this.creating,
        error: clearError ? null : (error ?? this.error),
      );
}

class SessionsController extends Notifier<SessionsState> {
  StreamSubscription<Map<String, dynamic>>? _sub;
  OcApi? _api;

  @override
  SessionsState build() {
    final api = ref.watch(apiProvider);
    _api = api;
    _sub?.cancel();
    _sub = null;
    if (api == null) return const SessionsState();
    final hub = ref.watch(eventHubProvider);
    _sub = hub.stream.listen(_onEvent);
    ref.onDispose(() => _sub?.cancel());
    Future.microtask(refresh);
    return const SessionsState(loading: true);
  }

  Future<void> refresh() async {
    final api = _api;
    if (api == null) return;
    final started = DateTime.now();
    state = state.copyWith(loading: true, clearError: true);
    try {
      final results = await Future.wait<Object>([api.sessions(), api.statuses()]);
      final sessions = results[0] as List<OcSession>;
      final statuses = results[1] as Map<String, dynamic>;
      final parsed = <String, String>{};
      for (final entry in statuses.entries) {
        final v = entry.value;
        parsed[entry.key] = v is Map ? '${v['type'] ?? 'idle'}' : '$v';
      }
      ocLog('sessions', 'refresh ok: ${sessions.length} sessions, ${parsed.length} statuses, ${DateTime.now().difference(started).inMilliseconds}ms');
      state = state.copyWith(sessions: sessions, statuses: parsed, loading: false);
    } catch (e) {
      ocLog('sessions', 'refresh failed after ${DateTime.now().difference(started).inMilliseconds}ms: $e');
      state = state.copyWith(loading: false, error: '$e');
    }
  }

  void _onEvent(Map<String, dynamic> event) {
    final type = event['type']?.toString() ?? '';
    if (type == 'message.part.updated' || type == 'message.updated' || type == 'message.part.delta') {
      return;
    }
    final props = (event['properties'] as Map?)?.cast<String, dynamic>() ?? const {};
    ocLog('sessions', 'event $type ${props['sessionID'] ?? ''}');
    switch (type) {
      case 'session.created':
      case 'session.updated':
        final info = (props['info'] as Map?)?.cast<String, dynamic>();
        if (info != null) _upsert(OcSession.fromRaw(info));
      case 'session.deleted':
        final info = (props['info'] as Map?)?.cast<String, dynamic>();
        final id = info?['id']?.toString() ?? props['sessionID']?.toString();
        if (id != null) {
          state = state.copyWith(sessions: state.sessions.where((s) => s.id != id).toList());
        }
      case 'session.idle':
        final id = props['sessionID']?.toString();
        if (id != null) {
          final map = Map<String, String>.from(state.statuses)..[id] = 'idle';
          state = state.copyWith(statuses: map);
        }
      case 'session.status':
        final id = props['sessionID']?.toString();
        final status = props['status'];
        if (id != null) {
          final map = Map<String, String>.from(state.statuses);
          map[id] = status is Map ? '${status['type'] ?? 'idle'}' : '${status ?? 'idle'}';
          state = state.copyWith(statuses: map);
        }
      case 'server.connected':
        if (!state.loading) unawaited(refresh());
      case 'session.error':
        unawaited(refresh());
    }
  }

  void _upsert(OcSession session) {
    if (session.id.isEmpty) return;
    final list = [...state.sessions];
    final index = list.indexWhere((s) => s.id == session.id);
    if (index >= 0) {
      list[index] = session;
    } else {
      list.insert(0, session);
    }
    list.sort((a, b) => b.updated.compareTo(a.updated));
    state = state.copyWith(sessions: list);
  }

  Future<OcSession?> create({OcModelRef? model, String? agent}) async {
    final api = _api;
    if (api == null || state.creating) return null;
    ocLog('sessions', 'create requested model=${model?.label} agent=$agent');
    state = state.copyWith(creating: true, clearError: true);
    try {
      final session = await api.createSession(model: model, agent: agent);
      ocLog('sessions', 'created ${session.id} title=${session.title} dir=${session.directory}');
      _upsert(session);
      state = state.copyWith(creating: false);
      return session;
    } catch (e) {
      ocLog('sessions', 'create failed: $e');
      state = state.copyWith(creating: false, error: '$e');
      return null;
    }
  }

  Future<void> delete(String id) async {
    final api = _api;
    if (api == null) return;
    try {
      await api.deleteSession(id);
      ocLog('sessions', 'deleted $id');
      state = state.copyWith(sessions: state.sessions.where((s) => s.id != id).toList());
    } catch (e) {
      ocLog('sessions', 'delete $id failed: $e');
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> rename(String id, String title) async {
    final api = _api;
    if (api == null) return;
    try {
      final updated = await api.renameSession(id, title);
      ocLog('sessions', 'renamed $id -> $title');
      _upsert(updated);
    } catch (e) {
      ocLog('sessions', 'rename $id failed: $e');
      state = state.copyWith(error: '$e');
    }
  }
}

final sessionsProvider =
    NotifierProvider<SessionsController, SessionsState>(SessionsController.new);
