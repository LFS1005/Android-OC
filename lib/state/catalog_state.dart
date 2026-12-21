import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import 'event_hub.dart';

class CatalogState {
  const CatalogState({
    required this.providers,
    required this.models,
    required this.agents,
    required this.commands,
  });

  final List<OcProviderInfo> providers;
  final List<OcModelInfo> models;
  final List<OcAgent> agents;
  final List<OcCommand> commands;

  OcAgent? agent(String? name) {
    if (name == null) return null;
    for (final a in agents) {
      if (a.name == name) return a;
    }
    return null;
  }

  OcModelInfo? model(OcModelRef? modelRef) {
    if (modelRef == null) return null;
    for (final m in models) {
      if (m.providerID == modelRef.providerID && m.id == modelRef.modelID) return m;
    }
    return null;
  }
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
