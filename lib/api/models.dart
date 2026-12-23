import 'dart:convert';
import 'dart:typed_data';

class OcAttachment {
  const OcAttachment({required this.filename, required this.mime, required this.bytes});

  final String filename;
  final String mime;
  final Uint8List bytes;

  String get dataUrl => 'data:$mime;base64,${base64Encode(bytes)}';

  Map<String, dynamic> toPart() => {
        'type': 'file',
        'mime': mime,
        'filename': filename,
        'url': dataUrl,
      };
}

class OcSession {
  const OcSession({
    required this.id,
    required this.title,
    required this.directory,
    required this.created,
    required this.updated,
    this.parentID,
    this.agent,
    this.projectID,
    this.model,
    this.summary,
    this.revertMessageID,
    this.revertPartID,
    this.cost,
    this.tokens,
    this.permission = const [],
  });

  final String id;
  final String title;
  final String directory;
  final int created;
  final int updated;
  final String? parentID;
  final String? agent;
  final String? projectID;
  final Map<String, dynamic>? model;
  final Map<String, dynamic>? summary;
  final String? revertMessageID;
  final String? revertPartID;
  final double? cost;
  final Map<String, dynamic>? tokens;
  final List<Map<String, dynamic>> permission;

  bool get reverted => revertMessageID != null && revertMessageID!.isNotEmpty;

  String get modelLabel {
    final id = model?['id'] ?? model?['modelID'];
    if (id == null) return '';
    return id.toString();
  }

  int get totalTokens {
    final t = tokens;
    if (t == null) return 0;
    int n(Object? v) => v is num ? v.toInt() : 0;
    final cache = (t['cache'] as Map?) ?? const {};
    return n(t['input']) + n(t['output']) + n(t['reasoning']) + n(cache['read']) + n(cache['write']);
  }

  factory OcSession.fromJson(Map<String, dynamic> json) {
    final time = (json['time'] as Map?)?.cast<String, dynamic>() ?? const {};
    final revert = (json['revert'] as Map?)?.cast<String, dynamic>();
    return OcSession(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled',
      directory: json['directory'] as String? ?? '',
      created: (time['created'] as num?)?.toInt() ?? 0,
      updated: (time['updated'] as num?)?.toInt() ?? (time['created'] as num?)?.toInt() ?? 0,
      parentID: json['parentID'] as String?,
      agent: json['agent'] as String?,
      projectID: json['projectID'] as String?,
      model: (json['model'] as Map?)?.cast<String, dynamic>(),
      summary: (json['summary'] as Map?)?.cast<String, dynamic>(),
      revertMessageID: revert?['messageID']?.toString(),
      revertPartID: revert?['partID']?.toString(),
      cost: (json['cost'] as num?)?.toDouble(),
      tokens: (json['tokens'] as Map?)?.cast<String, dynamic>(),
      permission: ((json['permission'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
    );
  }

  factory OcSession.fromRaw(Map<String, dynamic> json) => OcSession.fromJson(json);
}

class OcMessage {
  OcMessage({required this.info, required this.parts});

  final Map<String, dynamic> info;
  final List<Map<String, dynamic>> parts;

  String get id => info['id'] as String? ?? '';
  String get role => info['role'] as String? ?? '';
  String get agent => info['agent'] as String? ?? '';
  String get providerID => ((info['model'] as Map?)?['providerID'] as String?) ?? '';
  String get modelID => ((info['model'] as Map?)?['modelID'] as String?) ?? '';
  int get created => (((info['time'] as Map?)?['created']) as num?)?.toInt() ?? 0;

  String get plainText => parts
      .where((p) => p['type'] == 'text')
      .map((p) => p['text']?.toString() ?? '')
      .where((t) => t.trim().isNotEmpty)
      .join('\n\n');

  factory OcMessage.fromRaw(Map<String, dynamic> raw) {
    final parts = (raw['parts'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    return OcMessage(
      info: (raw['info'] as Map? ?? const {}).cast<String, dynamic>(),
      parts: parts,
    );
  }

  OcMessage copyWith({Map<String, dynamic>? info, List<Map<String, dynamic>>? parts}) =>
      OcMessage(info: info ?? this.info, parts: parts ?? this.parts);

  Map<String, dynamic> toRaw() => {'info': info, 'parts': parts};
}

class OcModelRef {
  const OcModelRef(this.providerID, this.modelID);

  final String providerID;
  final String modelID;

  String get label => '$providerID/$modelID';

  Map<String, dynamic> toJson() => {'providerID': providerID, 'modelID': modelID};

  @override
  bool operator ==(Object other) =>
      other is OcModelRef && other.providerID == providerID && other.modelID == modelID;

  @override
  int get hashCode => Object.hash(providerID, modelID);
}

class OcModelInfo {
  const OcModelInfo({
    required this.id,
    required this.name,
    required this.providerID,
    this.providerName = '',
    this.reasoning = false,
    this.attachment = false,
    this.toolcall = true,
    this.contextLimit = 0,
    this.outputLimit = 0,
    this.costInput = 0,
    this.costOutput = 0,
    this.inputModalities = const ['text'],
  });

  final String id;
  final String name;
  final String providerID;
  final String providerName;
  final bool reasoning;
  final bool attachment;
  final bool toolcall;
  final int contextLimit;
  final int outputLimit;
  final double costInput;
  final double costOutput;
  final List<String> inputModalities;

  String get label => '$providerID/$id';

  factory OcModelInfo.fromProviderModel(String providerID, String providerName, String modelKey, Map<String, dynamic> m) {
    final caps = (m['capabilities'] as Map?)?.cast<String, dynamic>() ?? const {};
    final limit = (m['limit'] as Map?)?.cast<String, dynamic>() ?? const {};
    final cost = (m['cost'] as Map?)?.cast<String, dynamic>() ?? const {};
    final input = (caps['input'] as Map?)?.cast<String, dynamic>() ?? const {};
    final modalities = input.entries.where((e) => e.value == true).map((e) => e.key).toList();
    final supportsImage = input['image'] == true;
    return OcModelInfo(
      id: m['id']?.toString() ?? modelKey,
      name: m['name']?.toString() ?? modelKey,
      providerID: providerID,
      providerName: providerName,
      reasoning: caps['reasoning'] == true || m['reasoning'] == true,
      attachment: supportsImage || (input.isEmpty && caps['attachment'] == true),
      toolcall: caps['toolcall'] != false,
      contextLimit: (limit['context'] as num?)?.toInt() ?? 0,
      outputLimit: (limit['output'] as num?)?.toInt() ?? 0,
      costInput: (cost['input'] as num?)?.toDouble() ?? 0,
      costOutput: (cost['output'] as num?)?.toDouble() ?? 0,
      inputModalities: modalities.isEmpty ? const ['text'] : modalities,
    );
  }
}

class OcProviderInfo {
  const OcProviderInfo({
    required this.id,
    required this.name,
    required this.source,
    required this.models,
    this.baseURL,
  });

  final String id;
  final String name;
  final String source;
  final List<OcModelInfo> models;
  final String? baseURL;

  bool get isCustom => id != 'opencode' && (source == 'config' || source == 'custom' || source == 'api');
}

class OcAgent {
  const OcAgent({
    required this.name,
    required this.description,
    required this.mode,
    this.permission = const [],
  });

  final String name;
  final String description;
  final String mode;
  final List<Map<String, dynamic>> permission;

  factory OcAgent.fromJson(Map<String, dynamic> j) => OcAgent(
        name: j['name'] as String? ?? '',
        description: j['description'] as String? ?? '',
        mode: j['mode'] as String? ?? '',
        permission: ((j['permission'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList(),
      );
}

class OcCommand {
  const OcCommand({required this.name, required this.description});

  final String name;
  final String description;

  factory OcCommand.fromJson(Map<String, dynamic> j) => OcCommand(
        name: j['name'] as String? ?? '',
        description: j['description'] as String? ?? '',
      );
}

class OcPermission {
  const OcPermission({
    required this.id,
    required this.sessionID,
    required this.permission,
    required this.patterns,
    required this.metadata,
    required this.always,
  });

  final String id;
  final String sessionID;
  final String permission;
  final List<String> patterns;
  final Map<String, dynamic> metadata;
  final List<String> always;

  factory OcPermission.fromJson(Map<String, dynamic> j) => OcPermission(
        id: j['id'] as String? ?? '',
        sessionID: j['sessionID'] as String? ?? '',
        permission: j['permission'] as String? ?? '',
        patterns: (j['patterns'] as List? ?? const []).map((e) => '$e').toList(),
        metadata: (j['metadata'] as Map? ?? const {}).cast<String, dynamic>(),
        always: (j['always'] as List? ?? const []).map((e) => '$e').toList(),
      );
}

class OcQuestionItem {
  const OcQuestionItem({
    required this.question,
    required this.header,
    required this.options,
    required this.multiple,
    required this.custom,
  });

  final String question;
  final String header;
  final List<OcQuestionOption> options;
  final bool multiple;
  final bool custom;

  factory OcQuestionItem.fromJson(Map<String, dynamic> j) => OcQuestionItem(
        question: j['question'] as String? ?? '',
        header: j['header'] as String? ?? '',
        options: (j['options'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => OcQuestionOption.fromJson(e.cast<String, dynamic>()))
            .toList(),
        multiple: j['multiple'] as bool? ?? false,
        custom: j['custom'] as bool? ?? false,
      );
}

class OcQuestionOption {
  const OcQuestionOption({required this.label, required this.description});

  final String label;
  final String description;

  factory OcQuestionOption.fromJson(Map<String, dynamic> j) => OcQuestionOption(
        label: j['label'] as String? ?? '',
        description: j['description'] as String? ?? '',
      );
}

class OcQuestionRequest {
  const OcQuestionRequest({required this.id, required this.sessionID, required this.questions});

  final String id;
  final String sessionID;
  final List<OcQuestionItem> questions;

  factory OcQuestionRequest.fromJson(Map<String, dynamic> j) => OcQuestionRequest(
        id: j['id'] as String? ?? '',
        sessionID: j['sessionID'] as String? ?? '',
        questions: (j['questions'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => OcQuestionItem.fromJson(e.cast<String, dynamic>()))
            .toList(),
      );
}

class OcTodo {
  const OcTodo({required this.content, required this.status, required this.priority});

  final String content;
  final String status;
  final String priority;

  factory OcTodo.fromJson(Map<String, dynamic> j) => OcTodo(
        content: j['content'] as String? ?? '',
        status: j['status'] as String? ?? '',
        priority: j['priority'] as String? ?? '',
      );
}
