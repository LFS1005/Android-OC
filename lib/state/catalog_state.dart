import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import 'event_hub.dart';

class CatalogState {
  CatalogState({
    required this.providers,
    required this.models,
    required this.agents,
    required this.commands,
  });

  final List<OcProviderInfo> providers;
  final List<OcModelInfo> models;
  final List<OcAgent> agents;
  final List<OcCommand> commands;

  late final Map<(String, String), OcModelInfo> _modelsById = () {
    final map = <(String, String), OcModelInfo>{};
    for (final m in models) {
      map.putIfAbsent((m.providerID, m.id), () => m);
    }
    return map;
  }();

  OcModelInfo? modelByIds(String providerID, String modelID) => _modelsById[(providerID, modelID)];

  OcAgent? agent(String? name) {
    if (name == null) return null;
    for (final a in agents) {
      if (a.name == name) return a;
    }
    return null;
  }

  OcModelInfo? model(OcModelRef? modelRef) =>
      modelRef == null ? null : _modelsById[(modelRef.providerID, modelRef.modelID)];
}

final catalogProvider = FutureProvider.autoDispose<CatalogState>((ref) async {
  final api = ref.watch(apiProvider);
  if (api == null) throw StateError('Not connected');
  final results = await Future.wait([api.providers(), api.agents(), api.commands()]);
  final providers = results[0] as List<OcProviderInfo>;
  return CatalogState(
    providers: providers,
    models: [for (final p in providers) ...p.models],
    agents: results[1] as List<OcAgent>,
    commands: results[2] as List<OcCommand>,
  );
});
