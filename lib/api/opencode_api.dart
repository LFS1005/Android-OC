import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../debug/diag.dart';
import '../l10n/app_strings.dart';
import 'models.dart';

class OcApiException implements Exception {
  OcApiException(this.message, {this.status});

  final String message;
  final int? status;

  @override
  String toString() => message;
}

class OcApi {
  OcApi({required this.base, this.password}) : _http = http.Client();

  final Uri base;
  final String? password;
  final http.Client _http;
  String? directory;

  Future<String?> ensureDirectory() async {
    if (directory != null && directory!.isNotEmpty) return directory;
    final host = base.host;
    if (host == '127.0.0.1' || host == 'localhost' || host == '::1') {
      directory = '/root';
      return directory;
    }
    try {
      final raw = await _send('GET', '/session');
      final list = raw is Map ? (raw['data'] as List? ?? const []) : (raw is List ? raw : const []);
      for (final s in list.whereType<Map>()) {
        final dir = s['directory']?.toString();
        if (dir != null && dir.isNotEmpty) {
          directory = dir;
          return directory;
        }
      }
    } catch (_) {}
    try {
      final raw = await _send('GET', '/project/current');
      final map = (raw as Map?)?.cast<String, dynamic>() ?? const {};
      final dir = (map['worktree'] ?? map['directory'] ?? map['path'])?.toString();
      if (dir != null && dir.isNotEmpty && dir != '/') directory = dir;
    } catch (e) {
      ocLog('api', 'resolve project directory failed: $e');
    }
    return directory;
  }

  void close() {
    _http.close();
  }

  Map<String, String> _headers([bool json = true]) => {
        if (json) 'content-type': 'application/json',
        'accept': json ? 'application/json' : 'text/event-stream',
        if (password != null && password!.isNotEmpty)
          'authorization': 'Basic ${base64Encode(utf8.encode('opencode:$password'))}',
      };

  Uri _uri(String path, [Map<String, String>? query, String? directory]) {
    final params = <String, String>{
      ...?query,
      if (directory != null && directory.isNotEmpty) 'directory': directory,
    };
    return base.replace(
      path: '${base.path.replaceAll(RegExp(r'/+$'), '')}$path',
      queryParameters: params.isEmpty ? null : params,
    );
  }

  Future<dynamic> _send(String method, String path,
      {Object? body, Map<String, String>? query, String? directory}) async {
    final started = DateTime.now();
    final uri = _uri(path, query, directory);
    ocLog('api', '→ $method ${uri.toString()}');
    try {
      final req = http.Request(method, uri);
      req.headers.addAll(_headers(body != null));
      if (body != null) req.body = jsonEncode(body);
      final streamed = await _http.send(req).timeout(const Duration(seconds: 60));
      final ms = DateTime.now().difference(started).inMilliseconds;
      if (streamed.statusCode == 204) {
        await streamed.stream.listen(null).cancel();
        ocLog('api', '✓ $method $path 204 ${ms}ms');
        return null;
      }
      final text = await streamed.stream.bytesToString().timeout(const Duration(seconds: 60));
      if (streamed.statusCode >= 400) {
        var message = text;
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map) {
            message = (decoded['data']?['message'] ?? decoded['message'] ?? decoded['error'] ?? text).toString();
          }
        } catch (_) {}
        final err = message.trim().isEmpty ? 'HTTP ${streamed.statusCode}' : message.trim();
        ocLog('api', '✗ $method $path ${streamed.statusCode} ${ms}ms: $err');
        throw OcApiException(err, status: streamed.statusCode);
      }
      ocLog('api', '✓ $method $path ${streamed.statusCode} ${ms}ms ${text.length}B');
      if (text.isEmpty) return null;
      return jsonDecode(text);
    } on OcApiException {
      rethrow;
    } catch (e) {
      final ms = DateTime.now().difference(started).inMilliseconds;
      ocLog('api', '✗ $method $path ${ms}ms: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> health() async {
    final raw = await _send('GET', '/global/health');
    return (raw as Map).cast<String, dynamic>();
  }

  Future<List<OcSession>> sessions({int? start}) async {
    final raw = await _send('GET', '/session');
    final list = raw is Map ? (raw['data'] as List? ?? const []) : (raw as List? ?? const []);
    final result = list
        .whereType<Map>()
        .map((e) => OcSession.fromRaw(e.cast<String, dynamic>()))
        .toList();
    result.sort((a, b) => b.updated.compareTo(a.updated));
    return result;
  }

  Future<OcSession> createSession({String? title, OcModelRef? model, String? agent}) async {
    final raw = await _send('POST', '/session', body: {
      if (title != null && title.isNotEmpty) 'title': title,
      if (model != null) 'model': {'id': model.modelID, 'providerID': model.providerID},
      'agent': ?agent,
    });
    return OcSession.fromRaw((raw as Map).cast<String, dynamic>());
  }

  Future<void> deleteSession(String id) => _send('DELETE', '/session/$id');

  Future<void> setSessionPermission(String sessionID, List<Map<String, dynamic>> permission,
          {String? directory}) =>
      _send('PATCH', '/session/$sessionID', directory: directory, body: {'permission': permission});

  Future<OcSession> renameSession(String id, String title) async {
    final raw = await _send('PATCH', '/session/$id', body: {'title': title});
    return OcSession.fromRaw((raw as Map).cast<String, dynamic>());
  }

  Future<OcSession> session(String id, {String? directory}) async {
    final raw = await _send('GET', '/session/$id', directory: directory);
    return OcSession.fromRaw((raw as Map).cast<String, dynamic>());
  }

  Future<OcSession> forkSession(String sessionID, {String? messageID, String? directory}) async {
    final raw = await _send('POST', '/session/$sessionID/fork', directory: directory, body: {
      if (messageID != null && messageID.isNotEmpty) 'messageID': messageID,
    });
    return OcSession.fromRaw((raw as Map).cast<String, dynamic>());
  }

  Future<OcSession> revertSession(String sessionID, String messageID, {String? partID, String? directory}) async {
    final raw = await _send('POST', '/session/$sessionID/revert', directory: directory, body: {
      'messageID': messageID,
      if (partID != null && partID.isNotEmpty) 'partID': partID,
    });
    return OcSession.fromRaw((raw as Map).cast<String, dynamic>());
  }

  Future<OcSession> unrevertSession(String sessionID, {String? directory}) async {
    final raw = await _send('POST', '/session/$sessionID/unrevert', directory: directory);
    return OcSession.fromRaw((raw as Map).cast<String, dynamic>());
  }

  Future<void> summarizeSession(String sessionID, {String? providerID, String? modelID, String? directory}) =>
      _send('POST', '/session/$sessionID/summarize', directory: directory, body: {
        if (providerID != null && providerID.isNotEmpty) 'providerID': providerID,
        if (modelID != null && modelID.isNotEmpty) 'modelID': modelID,
      });

  Future<void> shareSession(String sessionID, bool share, {String? directory}) =>
      _send(share ? 'POST' : 'DELETE', '/session/$sessionID/share', directory: directory);

  Future<void> deleteMessage(String sessionID, String messageID) =>
      _send('DELETE', '/session/$sessionID/message/$messageID');

  Future<Map<String, dynamic>> config() async {
    final raw = await _send('GET', '/global/config');
    return (raw as Map? ?? const {}).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> patchConfig(Map<String, dynamic> patch) async {
    final raw = await _send('PATCH', '/global/config', body: patch);
    return (raw as Map? ?? const {}).cast<String, dynamic>();
  }

  Future<bool> migrateLegacyVisionConfig() async {
    try {
      final config = await this.config();
      final providers = (config['provider'] as Map?)?.cast<String, dynamic>();
      if (providers == null) return false;
      var changed = false;
      for (final provider in providers.values) {
        if (provider is! Map) continue;
        final models = (provider['models'] as Map?)?.cast<String, dynamic>();
        if (models == null) continue;
        for (final model in models.values) {
          if (model is! Map) continue;
          if (model['attachment'] != true) continue;
          final modalities = (model['modalities'] as Map?)?.cast<String, dynamic>() ?? const {};
          final input = ((modalities['input'] as List?) ?? const []).map((e) => '$e').toList();
          if (input.contains('image')) continue;
          if (!input.contains('text')) input.insert(0, 'text');
          input.add('image');
          model['modalities'] = {...modalities, 'input': input};
          changed = true;
        }
      }
      if (changed) {
        await patchConfig({'provider': providers});
        ocLog('api', 'migrated legacy vision modalities for custom models');
      }
      return changed;
    } catch (e) {
      ocLog('api', 'vision config migration skipped: $e');
      return false;
    }
  }

  Future<void> setApiKey(String providerID, String key) =>
      _send('PUT', '/auth/$providerID', body: {'type': 'api', 'key': key});

  Future<void> removeApiKey(String providerID) => _send('DELETE', '/auth/$providerID');

  Future<List<String>> fetchRemoteModels(String baseUrl, String apiKey) async {
    var url = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (!url.endsWith('/models')) url = '$url/models';
    final uri = Uri.parse(url);
    ocLog('api', '→ GET $uri (remote models)');
    try {
      final response = await _http.get(uri, headers: {
        'accept': 'application/json',
        if (apiKey.trim().isNotEmpty) 'authorization': 'Bearer ${apiKey.trim()}',
      }).timeout(const Duration(seconds: 30));
      if (response.statusCode >= 400) {
        throw OcApiException(
          trg('获取模型失败 HTTP ${response.statusCode}: ${response.body}',
              'Failed to fetch models: HTTP ${response.statusCode}: ${response.body}'),
          status: response.statusCode,
        );
      }
      final decoded = jsonDecode(response.body);
      final ids = <String>[];
      void take(dynamic v) {
        if (v is String) {
          if (v.trim().isNotEmpty) ids.add(v.trim());
        } else if (v is Map) {
          final id = v['id'] ?? v['name'] ?? v['model'];
          if (id != null && '$id'.trim().isNotEmpty) ids.add('$id'.trim());
        }
      }

      if (decoded is List) {
        for (final e in decoded) {
          take(e);
        }
      } else if (decoded is Map) {
        final data = decoded['data'] ?? decoded['models'] ?? decoded['result'];
        if (data is List) {
          for (final e in data) {
            take(e);
          }
        } else if (data is Map) {
          for (final e in data.values) {
            take(e);
          }
        }
      }
      final unique = ids.toSet().toList()..sort();
      ocLog('api', '✓ remote models ${unique.length}');
      return unique;
    } on OcApiException {
      rethrow;
    } catch (e) {
      ocLog('api', '✗ remote models: $e');
      throw OcApiException(trg('获取模型失败: $e', 'Failed to fetch models: $e'));
    }
  }

  Future<List<OcMessage>> messages(String sessionID, {String? directory}) async {
    final raw = await _send('GET', '/session/$sessionID/message', directory: directory);
    final list = raw is Map ? (raw['data'] as List? ?? const []) : (raw as List? ?? const []);
    return list
        .whereType<Map>()
        .map((e) => OcMessage.fromRaw(e.cast<String, dynamic>()))
        .toList();
  }

  Future<void> promptAsync(
    String sessionID, {
    required String text,
    List<OcAttachment> attachments = const [],
    String? messageID,
    OcModelRef? model,
    String? agent,
    Map<String, bool>? tools,
    String? system,
    String? variant,
    String? directory,
  }) async {
    await _send('POST', '/session/$sessionID/prompt_async', directory: directory, body: {
      'messageID': ?messageID,
      if (model != null) 'model': model.toJson(),
      if (agent != null && agent.isNotEmpty) 'agent': agent,
      'tools': ?tools,
      if (system != null && system.isNotEmpty) 'system': system,
      if (variant != null && variant.isNotEmpty) 'variant': variant,
      'parts': [
        if (text.trim().isNotEmpty) {'type': 'text', 'text': text},
        for (final a in attachments) a.toPart(),
      ],
    });
  }

  Future<void> command(String sessionID, String command, String arguments,
      {String? agent, OcModelRef? model, String? messageID, String? directory}) async {
    await _send('POST', '/session/$sessionID/command', directory: directory, body: {
      'command': command,
      'arguments': arguments,
      if (agent != null && agent.isNotEmpty) 'agent': agent,
      if (model != null) 'model': model.label,
      'messageID': ?messageID,
    });
  }

  Future<void> abort(String sessionID, {String? directory}) =>
      _send('POST', '/session/$sessionID/abort', directory: directory);

  Future<Map<String, dynamic>> statuses({String? directory}) async {
    final raw = await _send('GET', '/session/status', directory: directory);
    return (raw as Map? ?? const {}).cast<String, dynamic>();
  }

  Future<List<Map<String, dynamic>>> todos(String sessionID, {String? directory}) async {
    final raw = await _send('GET', '/session/$sessionID/todo', directory: directory);
    final list = raw is List ? raw : const [];
    return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  Future<List<OcPermission>> permissions({String? directory}) async {
    final raw = await _send('GET', '/permission', directory: directory);
    return (raw as List? ?? const [])
        .whereType<Map>()
        .map((e) => OcPermission.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<void> replyPermission(String requestID, String reply, {String? message, String? directory}) =>
      _send('POST', '/permission/$requestID/reply', directory: directory, body: {
        'reply': reply,
        if (message != null && message.isNotEmpty) 'message': message,
      });

  Future<List<OcQuestionRequest>> questions({String? directory}) async {
    final raw = await _send('GET', '/question', directory: directory);
    return (raw as List? ?? const [])
        .whereType<Map>()
        .map((e) => OcQuestionRequest.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<void> replyQuestion(String requestID, List<List<String>> answers, {String? directory}) =>
      _send('POST', '/question/$requestID/reply', directory: directory, body: {'answers': answers});

  Future<void> rejectQuestion(String requestID, {String? directory}) =>
      _send('POST', '/question/$requestID/reject', directory: directory);

  Future<List<OcAgent>> agents() async {
    final raw = await _send('GET', '/agent');
    return (raw as List? ?? const [])
        .whereType<Map>()
        .map((e) => OcAgent.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<List<String>> toolIds({String? directory}) async {
    final raw = await _send('GET', '/experimental/tool/ids', directory: directory);
    return (raw as List? ?? const []).whereType<String>().toList();
  }

  Future<List<OcCommand>> commands({String? directory}) async {
    final raw = await _send('GET', '/command', directory: directory);
    return (raw as List? ?? const [])
        .whereType<Map>()
        .map((e) => OcCommand.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<List<OcProviderInfo>> providers() async {
    final raw = await _send('GET', '/config/providers');
    final providers = (raw as Map?)?['providers'] as List? ?? const [];
    final result = <OcProviderInfo>[];
    for (final p in providers.whereType<Map>()) {
      final providerID = p['id']?.toString() ?? '';
      final providerName = p['name']?.toString() ?? providerID;
      final source = p['source']?.toString() ?? '';
      final options = (p['options'] as Map?)?.cast<String, dynamic>() ?? const {};
      final baseURL = (options['baseURL'] ?? options['baseUrl'] ?? options['endpoint'])?.toString();
      final models = <OcModelInfo>[];
      final rawModels = p['models'];
      if (rawModels is Map) {
        for (final entry in rawModels.entries) {
          final value = entry.value;
          final map = value is Map ? value.cast<String, dynamic>() : <String, dynamic>{'id': entry.key.toString(), 'name': entry.key.toString()};
          models.add(OcModelInfo.fromProviderModel(providerID, providerName, entry.key.toString(), map));
        }
      }
      models.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      result.add(OcProviderInfo(
        id: providerID,
        name: providerName,
        source: source,
        models: models,
        baseURL: baseURL == null || baseURL.isEmpty ? null : baseURL,
      ));
    }
    result.sort((a, b) {
      final ac = a.isCustom ? 0 : 1;
      final bc = b.isCustom ? 0 : 1;
      if (ac != bc) return ac - bc;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return result;
  }

  Future<List<OcModelInfo>> models() async {
    final providers = await this.providers();
    return [for (final p in providers) ...p.models];
  }

  Stream<Map<String, dynamic>> events() {
    final client = http.Client();
    late final StreamController<Map<String, dynamic>> controller;
    var cancelled = false;

    Future<void> pump() async {
      try {
        ocLog('sse', 'connecting ${_uri('/global/event')}');
        final req = http.Request('GET', _uri('/global/event'));
        req.headers.addAll(_headers(false));
        final response = await client.send(req);
        if (cancelled) return;
        if (response.statusCode >= 400) {
          final text = await response.stream.bytesToString();
          ocLog('sse', '✗ status ${response.statusCode}: $text');
          throw OcApiException('SSE ${response.statusCode}: $text', status: response.statusCode);
        }
        ocLog('sse', 'connected status=${response.statusCode}');
        final data = StringBuffer();
        final lines = response.stream.transform(utf8.decoder).transform(const LineSplitter());
        var count = 0;
        await for (final line in lines) {
          if (cancelled) break;
          if (line.startsWith('data:')) {
            final chunk = line.substring(5).trimLeft();
            if (data.isNotEmpty) data.write('\n');
            data.write(chunk);
          } else if (line.isEmpty) {
            if (data.isEmpty) continue;
            final payload = data.toString();
            data.clear();
            try {
              final decoded = jsonDecode(payload);
              if (decoded is Map && !cancelled) {
                final rawEvent = decoded['payload'] is Map ? decoded['payload'] as Map : decoded;
                final event = rawEvent.cast<String, dynamic>();
                count++;
                if (count <= 5 || count % 50 == 0) ocLog('sse', 'event #$count ${event['type']}');
                controller.add(event);
              }
            } catch (e) {
              ocLog('sse', 'bad payload: $e');
            }
          }
        }
        if (!cancelled) ocLog('sse', 'stream ended after $count events');
      } catch (e) {
        if (!cancelled) {
          ocLog('sse', 'stream error: $e');
          if (!controller.isClosed) controller.addError(e);
        }
      } finally {
        client.close();
        if (!controller.isClosed) await controller.close();
      }
    }

    controller = StreamController<Map<String, dynamic>>(
      onListen: () => unawaited(pump()),
      onCancel: () async {
        cancelled = true;
        client.close();
      },
    );
    return controller.stream;
  }
}
