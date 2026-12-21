import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../debug/diag.dart';
import 'catalog_state.dart';
import 'event_hub.dart';

class ModelAdminState {
  const ModelAdminState({
    this.providers = const [],
    this.customConfig = const {},
    this.loading = false,
    this.saving = false,
    this.error,
  });

  final List<OcProviderInfo> providers;
  final Map<String, Map<String, dynamic>> customConfig;
  final bool loading;
  final bool saving;
  final String? error;

  List<OcProviderInfo> get customProviders =>
      providers.where((p) => customConfig.containsKey(p.id)).toList();

  List<OcProviderInfo> get builtinProviders =>
      providers.where((p) => !customConfig.containsKey(p.id)).toList();

  ModelAdminState copyWith({
    List<OcProviderInfo>? providers,
    Map<String, Map<String, dynamic>>? customConfig,
    bool? loading,
    bool? saving,
    String? error,
    bool clearError = false,
  }) =>
      ModelAdminState(
        providers: providers ?? this.providers,
        customConfig: customConfig ?? this.customConfig,
        loading: loading ?? this.loading,
        saving: saving ?? this.saving,
        error: clearError ? null : (error ?? this.error),
      );
}

class ModelAdminController extends Notifier<ModelAdminState> {
  @override
  ModelAdminState build() {
    ref.watch(apiProvider);
    Future.microtask(refresh);
    return const ModelAdminState(loading: true);
  }

  Future<void> refresh() async {
    final api = ref.read(apiProvider);
    if (api == null) {
      state = const ModelAdminState();
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final providers = await api.providers();
      Map<String, Map<String, dynamic>> custom = {};
      Set<String> disabled = {};
      try {
        final config = await api.config();
        disabled = ((config['disabled_providers'] as List?) ?? const []).map((e) => '$e').toSet();
        final raw = (config['provider'] as Map?)?.cast<String, dynamic>() ?? const {};
        for (final entry in raw.entries) {
          if (disabled.contains(entry.key)) continue;
          if (entry.value is Map) {
            custom[entry.key] = (entry.value as Map).cast<String, dynamic>();
          }
        }
      } catch (e) {
        ocLog('models', 'read config failed: $e');
      }
      providers.removeWhere((p) => disabled.contains(p.id));
      final known = {for (final p in providers) p.id};
      for (final entry in custom.entries) {
        if (known.contains(entry.key)) continue;
        final c = entry.value;
        final options = (c['options'] as Map?)?.cast<String, dynamic>() ?? const {};
        final rawModels = (c['models'] as Map?)?.cast<String, dynamic>() ?? const {};
        final models = <OcModelInfo>[];
        for (final m in rawModels.entries) {
          final map = m.value is Map
              ? (m.value as Map).cast<String, dynamic>()
              : <String, dynamic>{'name': m.key.toString()};
          models.add(OcModelInfo.fromProviderModel(entry.key, c['name']?.toString() ?? entry.key, m.key, map));
        }
        providers.add(OcProviderInfo(
          id: entry.key,
          name: c['name']?.toString() ?? entry.key,
          source: 'custom',
          models: models,
          baseURL: (options['baseURL'] ?? options['baseUrl'])?.toString(),
        ));
      }
      if (!ref.mounted) return;
      state = state.copyWith(providers: providers, customConfig: custom, loading: false);
    } catch (e) {
      ocLog('models', 'refresh failed: $e');
      if (ref.mounted) state = state.copyWith(loading: false, error: '$e');
    }
  }

  Future<void> saveProvider({
    String? originalId,
    required String id,
    required String name,
    required String baseUrl,
    required String apiKey,
    String npm = '@ai-sdk/openai-compatible',
    required Map<String, Map<String, dynamic>> models,
  }) async {
    final api = ref.read(apiProvider);
    if (api == null) return;
    state = state.copyWith(saving: true, clearError: true);
    try {
      final config = await api.config();
      final providers = (config['provider'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
      final disabled = ((config['disabled_providers'] as List?) ?? const []).map((e) => '$e').toList();
      final existing = originalId != null ? providers[originalId] : providers[id];
      final existingOptions = (existing is Map ? existing['options'] : null) as Map?;
      final oldKey = existingOptions?['apiKey']?.toString();
      final key = apiKey.trim().isEmpty ? (oldKey ?? '') : apiKey.trim();
      if (originalId != null && originalId != id) {
        providers.remove(originalId);
        if (!disabled.contains(originalId)) disabled.add(originalId);
      }
      disabled.remove(id);
      providers[id] = {
        if (existing is Map) ...existing.cast<String, dynamic>(),
        'npm': npm,
        'name': name,
        'options': {
          if (existingOptions != null) ...existingOptions.cast<String, dynamic>(),
          'baseURL': baseUrl.trim(),
          if (key.isNotEmpty) 'apiKey': key,
        },
        'models': models,
      };
      await api.patchConfig({
        'provider': providers,
        'disabled_providers': disabled,
      });
      ocLog('models', 'saved provider $id with ${models.length} models');
      ref.invalidate(catalogProvider);
      await refresh();
      state = state.copyWith(saving: false);
    } catch (e) {
      ocLog('models', 'saveProvider failed: $e');
      if (ref.mounted) state = state.copyWith(saving: false, error: '$e');
      rethrow;
    }
  }

  Future<void> deleteProvider(String id) async {
    final api = ref.read(apiProvider);
    if (api == null) return;
    state = state.copyWith(saving: true, clearError: true);
    try {
      final config = await api.config();
      final providers = (config['provider'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
      providers.remove(id);
      final disabled = ((config['disabled_providers'] as List?) ?? const []).map((e) => '$e').toSet();
      disabled.add(id);
      await api.patchConfig({
        'provider': providers,
        'disabled_providers': disabled.toList(),
      });
      ocLog('models', 'deleted provider $id');
      ref.invalidate(catalogProvider);
      await refresh();
      state = state.copyWith(saving: false);
    } catch (e) {
      ocLog('models', 'deleteProvider failed: $e');
      if (ref.mounted) state = state.copyWith(saving: false, error: '$e');
      rethrow;
    }
  }
}

final modelAdminProvider = NotifierProvider<ModelAdminController, ModelAdminState>(
  ModelAdminController.new,
);
