import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../feel/feel.dart';
import '../api/models.dart';
import '../api/opencode_api.dart';
import '../debug/diag.dart';
import '../l10n/app_strings.dart';
import 'event_hub.dart';

enum ChatPermissionMode { chatOnly, ask, autoAllow }

class ChatState {
  const ChatState({
    this.messages = const [],
    this.permissions = const [],
    this.questions = const [],
    this.todos = const [],
    this.status = 'idle',
    this.loading = true,
    this.sending = false,
    this.stopping = false,
    this.error,
    this.model,
    this.agent,
    this.permissionMode = ChatPermissionMode.ask,
    this.version,
    this.revertMessageID,
    this.forkingMessageID,
  });

  final List<OcMessage> messages;
  final List<OcPermission> permissions;
  final List<OcQuestionRequest> questions;
  final List<OcTodo> todos;
  final String status;
  final bool loading;
  final bool sending;
  final bool stopping;
  final String? error;
  final OcModelRef? model;
  final String? agent;
  final ChatPermissionMode permissionMode;
  final int? version;
  final String? revertMessageID;
  final String? forkingMessageID;

  bool get reverted => revertMessageID != null && revertMessageID!.isNotEmpty;

  bool get running => status == 'busy' || status == 'retry';

  ChatState copyWith({
    List<OcMessage>? messages,
    List<OcPermission>? permissions,
    List<OcQuestionRequest>? questions,
    List<OcTodo>? todos,
    String? status,
    bool? loading,
    bool? sending,
    bool? stopping,
    String? error,
    bool clearError = false,
    OcModelRef? model,
    bool clearModel = false,
    String? agent,
    ChatPermissionMode? permissionMode,
    int? version,
    String? revertMessageID,
    bool clearRevert = false,
    String? forkingMessageID,
    bool clearForking = false,
  }) =>
      ChatState(
        messages: messages ?? this.messages,
        permissions: permissions ?? this.permissions,
        questions: questions ?? this.questions,
        todos: todos ?? this.todos,
        status: status ?? this.status,
        loading: loading ?? this.loading,
        sending: sending ?? this.sending,
        stopping: stopping ?? this.stopping,
        error: clearError ? null : (error ?? this.error),
        model: clearModel ? null : (model ?? this.model),
        agent: agent ?? this.agent,
        permissionMode: permissionMode ?? this.permissionMode,
        version: version ?? this.version,
        revertMessageID: clearRevert ? null : (revertMessageID ?? this.revertMessageID),
        forkingMessageID: clearForking ? null : (forkingMessageID ?? this.forkingMessageID),
      );
}

class ChatController extends Notifier<ChatState> {
  ChatController(this.sessionId);

  final String sessionId;
  static const _uuid = Uuid();
  final List<OcCommand> _commands = [];
  StreamSubscription<Map<String, dynamic>>? _sub;
  OcApi? _api;
  EventHub? _hub;
  int _generation = 0;
  int _deltaCount = 0;
  String? _directory;
  List<String>? _toolIds;
  List<Map<String, dynamic>>? _baseSessionPermission;
  bool _permissionDirty = false;
  Future<void>? _permissionRestore;
  OcModelRef? _sessionModel;
  bool _initialized = false;
  bool _initializing = false;
  static const _fallbackToolIds = [
    'bash',
    'read',
    'glob',
    'grep',
    'edit',
    'write',
    'task',
    'webfetch',
    'todowrite',
    'websearch',
    'skill',
    'apply_patch',
    'question',
    'invalid',
  ];
  final _streamTexture = StreamTexture();
  final _toolStates = <String, String>{};
  Timer? _flushTimer;
  final List<({String messageID, String partID, String field, String delta})> _pendingDeltas = [];

  @override
  ChatState build() {
    final api = ref.watch(apiProvider);
    _api = api;
    _sub?.cancel();
    _sub = null;
    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingDeltas.clear();
    _generation++;
    _initialized = false;
    _initializing = false;
    _directory = null;
    _toolIds = null;
    _baseSessionPermission = null;
    _permissionDirty = false;
    _permissionRestore = null;
    _sessionModel = null;
    if (api == null) return const ChatState(loading: false);
    final hub = ref.watch(eventHubProvider);
    _hub = hub;
    _sub = hub.stream.listen(_onEvent);
    ref.onDispose(() {
      _flushTimer?.cancel();
      _flushTimer = null;
      _pendingDeltas.clear();
      _sub?.cancel();
      _sub = null;
    });
    final generation = _generation;
    Future.microtask(() => _init(api, generation));
    return const ChatState();
  }

  bool _alive(OcApi api, int generation) => ref.mounted && identical(api, _api) && generation == _generation;

  Future<void> _init(OcApi api, int generation) async {
    if (_initializing && generation == _generation) return;
    _initializing = true;
    final started = DateTime.now();
    ocLog('chat', 'init session=$sessionId gen=$generation');
    try {
      final session = await api.session(sessionId);
      if (!_alive(api, generation)) return;
      final directory = session.directory.isEmpty ? null : session.directory;
      _directory = directory;
      _sessionModel = _modelFromMap(session.model);
      final messages = await api.messages(sessionId, directory: directory);
      if (!_alive(api, generation)) return;
      // Show the conversation as soon as messages arrive; permissions/status/commands
      // are filled in right after without blocking the first readable frame.
      state = state.copyWith(
        messages: messages,
        revertMessageID: session.revertMessageID,
        clearRevert: !session.reverted,
        clearError: true,
      );
      final results = await Future.wait([
        api.statuses(directory: directory),
        api.permissions(directory: directory),
        api.questions(directory: directory),
        api.todos(sessionId, directory: directory),
        api.commands(directory: directory),
      ]);
      if (!_alive(api, generation)) return;
      final statuses = results[0] as Map<String, dynamic>;
      final permissions = (results[1] as List<OcPermission>)
          .where((p) => p.sessionID == sessionId)
          .toList();
      final questions = (results[2] as List<OcQuestionRequest>)
          .where((q) => q.sessionID == sessionId)
          .toList();
      final todos = (results[3] as List<Map<String, dynamic>>)
          .map((e) => OcTodo.fromJson(e))
          .toList();
      final commands = results[4] as List<OcCommand>;
      _commands
        ..clear()
        ..addAll(commands);
      final rawStatus = statuses[sessionId];
      final status = rawStatus is Map ? '${rawStatus['type'] ?? 'idle'}' : '${rawStatus ?? 'idle'}';
      ocLog('chat', 'init ok session=$sessionId dir=$directory in ${DateTime.now().difference(started).inMilliseconds}ms: '
          'messages=${messages.length} perms=${permissions.length} questions=${questions.length} '
          'todos=${todos.length} commands=${commands.length} status=$status revert=${session.revertMessageID}');
      final rules = session.permission;
      if (_looksLikeChatOnlyRules(rules)) {
        _permissionDirty = true;
      } else if (!_permissionDirty) {
        _baseSessionPermission = [for (final rule in rules) {...rule}];
      }
      _initialized = true;
      state = state.copyWith(
        permissions: permissions,
        questions: questions,
        todos: todos,
        status: status,
        loading: false,
        sending: false,
        stopping: false,
        revertMessageID: session.revertMessageID,
        clearRevert: !session.reverted,
        clearError: true,
      );
      if (state.permissionMode == ChatPermissionMode.autoAllow) {
        _approvePending(permissions);
      }
      if (_permissionDirty && state.permissionMode != ChatPermissionMode.chatOnly) {
        unawaited(_restorePermissionsAfterSwitch());
      }
    } catch (e, st) {
      if (!_alive(api, generation)) return;
      _initialized = false;
      ocLog('chat', 'init FAILED session=$sessionId after ${DateTime.now().difference(started).inMilliseconds}ms: $e');
      ocLog('chat', st.toString());
      state = state.copyWith(loading: false, error: '$e');
    } finally {
      if (generation == _generation) _initializing = false;
    }
  }

  Future<void> reload() async {
    final api = _api;
    if (api == null) return;
    await _init(api, _generation);
  }

  Future<void> refreshActions() async {
    final api = _api;
    if (api == null) return;
    try {
      final permissions =
          (await api.permissions(directory: _directory)).where((p) => p.sessionID == sessionId).toList();
      final questions = (await api.questions(directory: _directory)).where((q) => q.sessionID == sessionId).toList();
      if (!ref.mounted) return;
      state = state.copyWith(permissions: permissions, questions: questions);
      if (state.permissionMode == ChatPermissionMode.autoAllow) {
        _approvePending(permissions);
      }
    } catch (_) {}
  }

  void _approvePending(List<OcPermission> permissions) {
    if (permissions.isEmpty) return;
    final ids = permissions.map((p) => p.id).toSet();
    state = state.copyWith(
      permissions: state.permissions.where((p) => !ids.contains(p.id)).toList(),
    );
    for (final permission in permissions) {
      unawaited(_autoAllowPermission(permission));
    }
  }

  Future<void> _autoAllowPermission(OcPermission permission) async {
    final api = _api;
    if (api == null) return;
    try {
      await api.replyPermission(permission.id, 'once', directory: _directory);
      ocLog('chat', 'auto-allowed permission ${permission.id}');
    } catch (e) {
      ocLog('chat', 'auto-allow permission failed ${permission.id}: $e');
      if (!ref.mounted) return;
      state = state.copyWith(
        permissions: [...state.permissions.where((p) => p.id != permission.id), permission],
        error: '$e',
      );
    }
  }

  void _onEvent(Map<String, dynamic> event) {
    final type = event['type']?.toString() ?? '';
    final props = (event['properties'] as Map?)?.cast<String, dynamic>() ?? const {};
    if (props['sessionID'] != null && props['sessionID'] != sessionId) return;
    if (type == 'message.part.delta') {
      _deltaCount++;
      if (_deltaCount == 1 || _deltaCount % 200 == 0) {
        ocLog('chat', 'delta #$_deltaCount field=${props['field']} len=${props['delta']?.toString().length}');
      }
    } else if (type != 'message.part.updated' && type != 'message.updated') {
      ocLog('chat', 'event $type session=$sessionId ${props['status'] ?? ''}');
    }
    if (type != 'message.part.delta') _flushDeltas();
    switch (type) {
      case 'message.updated':
        final info = (props['info'] as Map?)?.cast<String, dynamic>();
        if (info == null) return;
        if (info['sessionID'] != sessionId) return;
        _upsertMessage(
          OcMessage(
            info: info,
            parts: _messagesWithId(info['id']?.toString())?.parts ?? const [],
          ),
        );
      case 'message.part.delta':
        final messageID = props['messageID']?.toString() ?? '';
        final partID = props['partID']?.toString() ?? '';
        final field = props['field']?.toString() ?? 'text';
        final delta = props['delta']?.toString() ?? '';
        if (messageID.isNotEmpty && partID.isNotEmpty && delta.isNotEmpty) {
          _queueDelta(messageID, partID, field, delta);
        }
      case 'message.part.updated':
        final part = (props['part'] as Map?)?.cast<String, dynamic>();
        if (part == null) return;
        if (part['sessionID'] != sessionId) return;
        _upsertPart(part);
        if (part['type'] == 'tool') {
          final id = part['id']?.toString() ?? '';
          final status = (part['state'] as Map?)?['status']?.toString() ?? part['status']?.toString() ?? '';
          final previous = _toolStates[id];
          if (id.isNotEmpty && status != previous) {
            _toolStates[id] = status;
            if (status == 'running' || status == 'pending') {
              Feel.tool();
            } else if (status == 'completed') {
              Feel.tool(ok: true);
            } else if (status == 'error') {
              Feel.tool(ok: false);
            }
          }
        }
      case 'message.part.removed':
        final messageID = props['messageID']?.toString();
        final partID = props['partID']?.toString();
        if (messageID != null && partID != null) _removePart(messageID, partID);
      case 'message.removed':
        final messageID = props['messageID']?.toString();
        if (messageID != null) {
          state = state.copyWith(messages: state.messages.where((m) => m.id != messageID).toList());
        }
      case 'session.status':
        final s = props['status'];
        final next = s is Map ? '${s['type'] ?? 'idle'}' : '${s ?? 'idle'}';
        state = state.copyWith(
          status: next,
          sending: false,
          stopping: next == 'busy' || next == 'retry' ? state.stopping : false,
        );
      case 'session.idle':
        final wasBusy = state.status != 'idle';
        final wasStopping = state.stopping;
        state = state.copyWith(status: 'idle', stopping: false, sending: false);
        if (wasBusy && !wasStopping) {
          Feel.finished(once: state.messages.isEmpty ? null : state.messages.last.id);
        }
        final api = _api;
        if (api != null) unawaited(_syncMessages(api));
      case 'session.updated':
        final info = (props['info'] as Map?)?.cast<String, dynamic>();
        final revert = (info?['revert'] as Map?)?.cast<String, dynamic>();
        final revertID = revert?['messageID']?.toString();
        if (revertID != null && revertID.isNotEmpty) {
          state = state.copyWith(revertMessageID: revertID);
        } else if (info != null && info.containsKey('revert')) {
          state = state.copyWith(clearRevert: true);
        }
      case 'server.connected':
        final api = _api;
        if (api != null) {
          if (_initialized) {
            unawaited(_resync(api));
          } else {
            unawaited(_init(api, _generation));
          }
        }
      case 'session.error':
        final err = props['error'];
        final text = err is Map ? (err['data']?['message'] ?? err['name'] ?? '$err') : '$err';
        Feel.haptic(Haptic.error);
        state = state.copyWith(error: '$text', status: 'idle', stopping: false, sending: false);
      case 'permission.asked':
        final p = OcPermission.fromJson(props);
        if (p.sessionID == sessionId) {
          if (state.permissionMode == ChatPermissionMode.autoAllow) {
            unawaited(_autoAllowPermission(p));
          } else {
            Feel.haptic(Haptic.approval);
            final list = [...state.permissions.where((e) => e.id != p.id), p];
            state = state.copyWith(permissions: list);
          }
        }
      case 'permission.replied':
        final id = props['requestID']?.toString() ?? props['id']?.toString();
        if (id != null) {
          state = state.copyWith(permissions: state.permissions.where((p) => p.id != id).toList());
        }
      case 'question.asked':
        final q = OcQuestionRequest.fromJson(props);
        if (q.sessionID == sessionId) {
          Feel.haptic(Haptic.question);
          final list = [...state.questions.where((e) => e.id != q.id), q];
          state = state.copyWith(questions: list);
        }
      case 'question.replied':
      case 'question.rejected':
        final id = props['requestID']?.toString() ?? props['id']?.toString();
        if (id != null) {
          state = state.copyWith(questions: state.questions.where((q) => q.id != id).toList());
        }
      case 'todo.updated':
        final todos = (props['todos'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => OcTodo.fromJson(e.cast<String, dynamic>()))
            .toList();
        state = state.copyWith(todos: todos);
    }
  }

  OcMessage? _messagesWithId(String? id) {
    if (id == null) return null;
    for (final m in state.messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  void _upsertMessage(OcMessage message) {
    if (message.id.isEmpty) return;
    final list = [...state.messages];
    final index = list.indexWhere((m) => m.id == message.id);
    if (index >= 0) {
      list[index] = message;
    } else {
      list.add(message);
    }
    state = state.copyWith(messages: list);
  }

  void _upsertPart(Map<String, dynamic> part) {
    final messageID = part['messageID']?.toString() ?? '';
    final partID = part['id']?.toString() ?? '';
    if (messageID.isEmpty || partID.isEmpty) return;
    final list = [...state.messages];
    var index = list.indexWhere((m) => m.id == messageID);
    if (index < 0) {
      if (messageID != _optimisticIdFor(part)) {
        list.add(OcMessage(
          info: {
            'id': messageID,
            'sessionID': sessionId,
            'role': 'assistant',
            'time': {'created': DateTime.now().millisecondsSinceEpoch},
          },
          parts: [part],
        ));
        state = state.copyWith(messages: list);
        return;
      }
      return;
    }
    final message = list[index];
    final parts = [...message.parts];
    var pIndex = parts.indexWhere((p) => p['id']?.toString() == partID);
    if (pIndex >= 0) {
      parts[pIndex] = part;
    } else {
      final hadOptimistic = parts.any((p) => p['_optimistic'] == true);
      if (hadOptimistic) {
        parts.removeWhere((p) => p['_optimistic'] == true);
        pIndex = parts.indexWhere((p) => p['id']?.toString() == partID);
      }
      if (pIndex >= 0) {
        parts[pIndex] = part;
      } else {
        parts.add(part);
      }
    }
    list[index] = message.copyWith(parts: parts);
    state = state.copyWith(messages: list);
  }

  String? _optimisticIdFor(Map<String, dynamic> part) => null;

  void _queueDelta(String messageID, String partID, String field, String delta) {
    _pendingDeltas.add((messageID: messageID, partID: partID, field: field, delta: delta));
    _flushTimer ??= Timer(const Duration(milliseconds: 32), () {
      _flushTimer = null;
      _flushDeltas();
    });
  }

  void _flushDeltas() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_pendingDeltas.isEmpty || !ref.mounted) return;
    final batch = List.of(_pendingDeltas);
    _pendingDeltas.clear();
    final list = [...state.messages];
    final workingParts = <int, List<Map<String, dynamic>>>{};
    final workingPartMaps = <(String, String), Map<String, dynamic>>{};
    for (final d in batch) {
      var index = list.indexWhere((m) => m.id == d.messageID);
      if (index < 0) {
        list.add(OcMessage(
          info: {
            'id': d.messageID,
            'sessionID': sessionId,
            'role': 'assistant',
            'time': {'created': DateTime.now().millisecondsSinceEpoch},
          },
          parts: const [],
        ));
        index = list.length - 1;
      }
      final parts = workingParts.putIfAbsent(index, () => [...list[index].parts]);
      final mapKey = (d.messageID, d.partID);
      var part = workingPartMaps[mapKey];
      if (part == null) {
        var pIndex = parts.indexWhere((p) => p['id']?.toString() == d.partID);
        if (pIndex < 0) {
          part = {
            'id': d.partID,
            'sessionID': sessionId,
            'messageID': d.messageID,
            'type': d.field == 'reasoning' ? 'reasoning' : 'text',
            d.field: '',
          };
          parts.add(part);
        } else {
          part = {...parts[pIndex]};
          parts[pIndex] = part;
        }
        workingPartMaps[mapKey] = part;
      }
      part[d.field] = '${part[d.field] ?? ''}${d.delta}';
      if (d.field == 'text') Feel.feedStream(_streamTexture, '${part[d.field]}');
    }
    for (final entry in workingParts.entries) {
      list[entry.key] = list[entry.key].copyWith(parts: entry.value);
    }
    state = state.copyWith(messages: list);
  }

  void _removePart(String messageID, String partID) {
    final list = [...state.messages];
    final index = list.indexWhere((m) => m.id == messageID);
    if (index < 0) return;
    final message = list[index];
    list[index] = message.copyWith(
      parts: message.parts.where((p) => p['id']?.toString() != partID).toList(),
    );
    state = state.copyWith(messages: list);
  }

  Future<void> _resync(OcApi api) async {
    if (state.loading) return;
    try {
      final results = await Future.wait([
        api.messages(sessionId, directory: _directory),
        api.statuses(directory: _directory),
        api.permissions(directory: _directory),
        api.questions(directory: _directory),
      ]);
      if (!ref.mounted || !identical(api, _api)) return;
      final serverMessages = results[0] as List<OcMessage>;
      final statuses = results[1] as Map<String, dynamic>;
      final permissions = (results[2] as List<OcPermission>)
          .where((p) => p.sessionID == sessionId)
          .toList();
      final questions = (results[3] as List<OcQuestionRequest>)
          .where((q) => q.sessionID == sessionId)
          .toList();
      final rawStatus = statuses[sessionId];
      final status = rawStatus is Map ? '${rawStatus['type'] ?? 'idle'}' : '${rawStatus ?? 'idle'}';
      final serverIds = serverMessages.map((m) => m.id).toSet();
      final extras = state.messages
          .where((m) =>
              !serverIds.contains(m.id) &&
              m.role == 'user' &&
              m.parts.any((p) => p['_optimistic'] == true))
          .toList();
      final messages = [...serverMessages, ...extras];
      final active = status == 'busy' || status == 'retry';
      state = state.copyWith(
        messages: messages,
        permissions: permissions,
        questions: questions,
        status: status,
        loading: false,
        sending: active && state.sending,
        stopping: active && state.stopping,
        clearError: true,
      );
      ocLog('chat', 'resync session=$sessionId messages=${messages.length} status=$status');
    } catch (e) {
      ocLog('chat', 'resync failed: $e');
    }
  }

  Future<void> _syncMessages(OcApi api) async {
    try {
      final messages = await api.messages(sessionId, directory: _directory);
      if (!ref.mounted || !identical(api, _api)) return;
      ocLog('chat', 'sync messages session=$sessionId count=${messages.length}');
      state = state.copyWith(messages: messages);
    } catch (e) {
      ocLog('chat', 'sync messages failed: $e');
    }
  }

  Future<void> send(String raw, {List<OcAttachment> attachments = const []}) async {
    final text = raw.trim();
    final api = _api;
    if ((text.isEmpty && attachments.isEmpty) || api == null || state.sending) return;
    if (text.startsWith('/') && attachments.isEmpty) {
      final space = text.indexOf(RegExp(r'\s'));
      final name = (space < 0 ? text.substring(1) : text.substring(1, space)).trim();
      final args = space < 0 ? '' : text.substring(space + 1).trim();
      if (_commands.any((c) => c.name == name)) {
        try {
          state = state.copyWith(sending: true, clearError: true, status: 'busy');
          await api.command(sessionId, name, args, agent: state.agent, model: state.model, directory: _directory);
          state = state.copyWith(sending: false);
        } catch (e) {
          state = state.copyWith(sending: false, error: '$e', status: 'idle');
        }
        return;
      }
    }
    _streamTexture.reset();
    _toolStates.clear();
    final messageID = 'msg_${_uuid.v4().replaceAll('-', '')}';
    final partID = 'prt_${_uuid.v4().replaceAll('-', '')}';
    final now = DateTime.now().millisecondsSinceEpoch;
    ocLog('chat', 'send session=$sessionId messageID=$messageID model=${state.model?.label} agent=${state.agent} len=${text.length} images=${attachments.length}');
    final optimistic = OcMessage(
      info: {
        'id': messageID,
        'sessionID': sessionId,
        'role': 'user',
        'time': {'created': now},
        if (state.agent != null) 'agent': state.agent,
        if (state.model != null)
          'model': {
            'providerID': state.model!.providerID,
            'modelID': state.model!.modelID,
          },
      },
      parts: [
        if (text.isNotEmpty)
          {
            'id': partID,
            'sessionID': sessionId,
            'messageID': messageID,
            'type': 'text',
            'text': text,
            '_optimistic': true,
            'time': {'start': now},
          },
        for (var i = 0; i < attachments.length; i++)
          {
            'id': 'prt_${i}_$partID',
            'sessionID': sessionId,
            'messageID': messageID,
            'type': 'file',
            'mime': attachments[i].mime,
            'filename': attachments[i].filename,
            'url': attachments[i].dataUrl,
            '_optimistic': true,
          },
      ],
    );
    state = state.copyWith(
      messages: [...state.messages, optimistic],
      sending: true,
      clearError: true,
      status: 'busy',
    );
    _hub?.ensureFresh();
    try {
      final pendingRestore = _permissionRestore;
      if (pendingRestore != null) await pendingRestore;
      if (state.permissionMode != ChatPermissionMode.chatOnly && _permissionDirty) {
        await _ensurePermissionRestored();
      }
      final chatOnly = state.permissionMode == ChatPermissionMode.chatOnly;
      Map<String, bool>? tools;
      if (chatOnly) {
        final ids = await _resolveToolIds();
        tools = {for (final id in ids) id: false};
      }
      final modeAtSend = chatOnly ? ChatPermissionMode.chatOnly : state.permissionMode;
      await api.promptAsync(
        sessionId,
        text: text,
        attachments: attachments,
        messageID: messageID,
        model: state.model,
        agent: state.agent,
        tools: tools,
        system: _permissionModeInstruction(modeAtSend),
        directory: _directory,
      );
      if (chatOnly) {
        _permissionDirty = true;
        if (state.permissionMode != ChatPermissionMode.chatOnly) {
          unawaited(_restorePermissionsAfterSwitch());
        }
      }
      ocLog('chat', 'send accepted session=$sessionId messageID=$messageID');
      if (ref.mounted) state = state.copyWith(sending: false);
    } catch (e) {
      if (!ref.mounted) return;
      ocLog('chat', 'send FAILED messageID=$messageID: $e');
      state = state.copyWith(
        sending: false,
        status: 'idle',
        error: '$e',
        messages: state.messages.where((m) => m.id != messageID).toList(),
      );
    }
  }

  Future<void> stop() async {
    final api = _api;
    if (api == null) return;
    ocLog('chat', 'abort requested session=$sessionId');
    state = state.copyWith(stopping: true);
    try {
      await api.abort(sessionId, directory: _directory).timeout(const Duration(seconds: 8));
      ocLog('chat', 'abort ok session=$sessionId');
      Feel.stopped();
      if (ref.mounted) state = state.copyWith(status: 'idle', stopping: false, sending: false);
      await _syncMessages(api);
    } catch (e) {
      ocLog('chat', 'abort failed: $e');
      if (ref.mounted) state = state.copyWith(stopping: false, error: '$e');
      unawaited(_resync(api));
    }
  }

  Future<void> replyPermission(String id, String reply) async {
    final api = _api;
    if (api == null) return;
    final previous = state.permissions;
    state = state.copyWith(permissions: previous.where((p) => p.id != id).toList());
    try {
      await api.replyPermission(id, reply, directory: _directory);
    } catch (e) {
      if (ref.mounted) state = state.copyWith(permissions: previous, error: '$e');
    }
  }

  Future<void> answerQuestion(String id, List<List<String>> answers) async {
    final api = _api;
    if (api == null) return;
    final previous = state.questions;
    state = state.copyWith(questions: previous.where((q) => q.id != id).toList());
    try {
      await api.replyQuestion(id, answers, directory: _directory);
    } catch (e) {
      if (ref.mounted) state = state.copyWith(questions: previous, error: '$e');
    }
  }

  Future<void> rejectQuestion(String id) async {
    final api = _api;
    if (api == null) return;
    final previous = state.questions;
    state = state.copyWith(questions: previous.where((q) => q.id != id).toList());
    try {
      await api.rejectQuestion(id, directory: _directory);
    } catch (e) {
      if (ref.mounted) state = state.copyWith(questions: previous, error: '$e');
    }
  }

  Future<OcSession?> forkFromMessage(String messageID, {String? forkAtMessageID}) async {
    final api = _api;
    if (api == null || state.forkingMessageID != null) return null;
    state = state.copyWith(forkingMessageID: messageID, clearError: true);
    try {
      final session = await api.forkSession(sessionId, messageID: forkAtMessageID, directory: _directory);
      ocLog('chat', 'fork ok from=$sessionId message=$messageID at=$forkAtMessageID -> ${session.id}');
      if (ref.mounted) state = state.copyWith(clearForking: true);
      return session;
    } catch (e) {
      ocLog('chat', 'fork failed: $e');
      if (ref.mounted) state = state.copyWith(clearForking: true, error: '$e');
      return null;
    }
  }

  Future<String?> revertToMessage(String messageID) async {
    final api = _api;
    if (api == null) return null;
    final index = state.messages.indexWhere((m) => m.id == messageID);
    final text = index >= 0 ? state.messages[index].plainText : null;
    try {
      await api.revertSession(sessionId, messageID, directory: _directory);
      if (!ref.mounted) return text;
      final remaining = index >= 0 ? state.messages.sublist(0, index) : state.messages;
      state = state.copyWith(
        messages: remaining,
        revertMessageID: messageID,
        status: 'idle',
        clearError: true,
      );
      ocLog('chat', 'revert ok session=$sessionId message=$messageID remaining=${remaining.length}');
      return text;
    } catch (e) {
      ocLog('chat', 'revert failed: $e');
      if (ref.mounted) state = state.copyWith(error: '$e');
      return null;
    }
  }

  Future<void> unrevert() async {
    final api = _api;
    if (api == null) return;
    try {
      await api.unrevertSession(sessionId, directory: _directory);
      ocLog('chat', 'unrevert ok session=$sessionId');
      if (!ref.mounted) return;
      state = state.copyWith(clearRevert: true);
      await reload();
    } catch (e) {
      ocLog('chat', 'unrevert failed: $e');
      if (ref.mounted) state = state.copyWith(error: '$e');
    }
  }

  Future<void> regenerateLast() async {
    final messages = state.messages;
    int ai = -1;
    for (var i = messages.length - 1; i >= 0; i--) {
      if (messages[i].role == 'assistant') {
        ai = i;
        break;
      }
    }
    if (ai < 0) return;
    int user = -1;
    for (var i = ai - 1; i >= 0; i--) {
      if (messages[i].role == 'user') {
        user = i;
        break;
      }
    }
    if (user < 0) return;
    final text = messages[user].plainText;
    if (text.trim().isEmpty) return;
    final reverted = await revertToMessage(messages[user].id);
    if (reverted == null) return;
    await send(text);
  }

  static OcModelRef? _modelFromMap(Map<String, dynamic>? raw) {
    if (raw == null) return null;
    final providerID = (raw['providerID'] ?? raw['provider'])?.toString() ?? '';
    final modelID = (raw['id'] ?? raw['modelID'])?.toString() ?? '';
    if (providerID.isEmpty || modelID.isEmpty) return null;
    return OcModelRef(providerID, modelID);
  }

  OcModelRef? _lastAssistantModel() {
    final messages = state.messages;
    for (var i = messages.length - 1; i >= 0; i--) {
      final m = messages[i];
      if (m.role != 'assistant') continue;
      if (m.providerID.isEmpty || m.modelID.isEmpty) continue;
      return OcModelRef(m.providerID, m.modelID);
    }
    return null;
  }

  Future<bool> summarize({OcModelRef? fallbackModel}) async {
    final api = _api;
    if (api == null) return false;
    final model = state.model ?? _sessionModel ?? fallbackModel ?? _lastAssistantModel();
    if (model == null) {
      if (ref.mounted) {
        state = state.copyWith(
          error: trg('未找到可用模型，无法压缩上下文', 'No model available to compact context'),
        );
      }
      return false;
    }
    try {
      await api.summarizeSession(
        sessionId,
        providerID: model.providerID,
        modelID: model.modelID,
        directory: _directory,
      );
      ocLog('chat', 'summarize requested session=$sessionId model=${model.label}');
      if (ref.mounted) state = state.copyWith(clearError: true);
      return true;
    } catch (e) {
      ocLog('chat', 'summarize failed: $e');
      if (ref.mounted) state = state.copyWith(error: '$e');
      return false;
    }
  }

  Future<void> toggleShare(bool share) async {
    final api = _api;
    if (api == null) return;
    try {
      await api.shareSession(sessionId, share, directory: _directory);
      ocLog('chat', 'share=${share ? 'on' : 'off'} session=$sessionId');
    } catch (e) {
      ocLog('chat', 'share failed: $e');
      if (ref.mounted) state = state.copyWith(error: '$e');
    }
  }

  void setModel(OcModelRef? model) => state = state.copyWith(model: model, clearModel: model == null);

  void setAgent(String? agent) => state = state.copyWith(agent: agent);

  void setPermissionMode(ChatPermissionMode mode) {
    if (state.permissionMode == mode) return;
    final previous = state.permissionMode;
    state = state.copyWith(permissionMode: mode);
    if (mode == ChatPermissionMode.autoAllow) {
      _approvePending([...state.permissions]);
    }
    if (previous == ChatPermissionMode.chatOnly && mode != ChatPermissionMode.chatOnly && _permissionDirty) {
      unawaited(_restorePermissionsAfterSwitch());
    }
  }

  String _permissionModeInstruction(ChatPermissionMode mode) => switch (mode) {
        ChatPermissionMode.chatOnly =>
          '【权限模式通知】你当前在仅对话模式，禁止调用任何工具。只允许使用文本回复；即使用户要求执行命令、读写文件或调用工具，也不要调用任何工具，并提醒用户切换到「正常询问」或「自动允许」模式。',
        ChatPermissionMode.ask => '【权限模式通知】你当前在正常询问模式，可以调用可用工具。',
        ChatPermissionMode.autoAllow => '【权限模式通知】你当前在自动允许模式，可以调用可用工具。',
      };

  bool _looksLikeChatOnlyRules(List<Map<String, dynamic>> rules) {
    if (rules.length < 5) return false;
    final known = {..._fallbackToolIds, ...?_toolIds};
    var matched = 0;
    for (final rule in rules) {
      if (rule['pattern'] != '*' || rule['action'] != 'deny') return false;
      final permission = rule['permission']?.toString() ?? '';
      if (known.contains(permission) || permission == 'edit' || permission == 'read') matched++;
    }
    return matched >= 5;
  }

  Future<void> _restorePermissionsAfterSwitch() async {
    try {
      await _ensurePermissionRestored();
    } catch (e) {
      ocLog('chat', 'restore permissions failed session=$sessionId: $e');
      if (ref.mounted) state = state.copyWith(error: '$e');
    }
  }

  Future<void> _ensurePermissionRestored() {
    if (!_permissionDirty) return Future<void>.value();
    final pending = _permissionRestore;
    if (pending != null) return pending;
    final future = _restoreSessionPermission().whenComplete(() => _permissionRestore = null);
    _permissionRestore = future;
    return future;
  }

  Future<void> _restoreSessionPermission() async {
    final api = _api;
    if (api == null || !_permissionDirty) return;
    final ids = <String>{..._fallbackToolIds, ...(await _resolveToolIds())};
    final keys = <String>{'edit', 'read', 'bash'};
    for (final id in ids) {
      keys.add(switch (id) {
        'write' || 'edit' || 'apply_patch' => 'edit',
        'list_mcp_resources' || 'list_mcp_resource_templates' || 'read_mcp_resource' => 'read',
        _ => id,
      });
    }
    final rules = <Map<String, dynamic>>[
      for (final key in keys) {'permission': key, 'pattern': '*', 'action': 'ask'},
    ];
    try {
      final agents = await api.agents();
      OcAgent? agent;
      final wanted = state.agent?.isNotEmpty == true ? state.agent! : 'build';
      for (final entry in agents) {
        if (entry.name == wanted) {
          agent = entry;
          break;
        }
      }
      if (agent == null) {
        for (final entry in agents) {
          if (entry.name == 'build') {
            agent = entry;
            break;
          }
        }
      }
      if (agent != null) rules.addAll(agent.permission);
    } catch (e) {
      ocLog('chat', 'restore permissions agent fetch failed session=$sessionId: $e');
    }
    final base = _baseSessionPermission;
    if (base != null) rules.addAll(base);
    if (!identical(api, _api) || !ref.mounted) return;
    await api.setSessionPermission(sessionId, rules, directory: _directory);
    if (!identical(api, _api)) return;
    _permissionDirty = false;
    ocLog('chat', 'restored session permissions session=$sessionId rules=${rules.length}');
  }

  Future<List<String>> _resolveToolIds() async {
    final cached = _toolIds;
    if (cached != null) return cached;
    try {
      final api = _api;
      if (api != null) {
        final ids = await api.toolIds(directory: _directory);
        if (ids.isNotEmpty) {
          _toolIds = ids;
          return ids;
        }
      }
    } catch (e) {
      ocLog('chat', 'tool ids fetch failed: $e');
    }
    return _fallbackToolIds;
  }

  void clearError() => state = state.copyWith(clearError: true);
}

final chatProvider = NotifierProvider.autoDispose.family<ChatController, ChatState, String>(
  ChatController.new,
);
