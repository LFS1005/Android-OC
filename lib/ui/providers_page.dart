import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../feel/feel.dart';
import '../l10n/app_strings.dart';
import '../state/appearance_state.dart';
import '../state/event_hub.dart';
import '../state/model_admin_state.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

class ProvidersPage extends ConsumerStatefulWidget {
  const ProvidersPage({super.key});

  @override
  ConsumerState<ProvidersPage> createState() => _ProvidersPageState();
}

class _ProvidersPageState extends ConsumerState<ProvidersPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(modelAdminProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appearanceProvider);
    final admin = ref.watch(modelAdminProvider);
    final custom = admin.customProviders;
    final builtin = admin.builtinProviders;
    return Scaffold(
      body: OcBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                child: LiquidGlass(
                  borderRadius: 999,
                  padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.tr('模型管理'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                            Text(context.tr('自定义供应商与模型配置'),
                                style: const TextStyle(color: OcColors.muted, fontSize: 11)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: context.tr('刷新'),
                        visualDensity: VisualDensity.compact,
                        onPressed: admin.loading ? null : () => ref.read(modelAdminProvider.notifier).refresh(),
                        icon: admin.loading
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.refresh_rounded),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
                        onPressed: () => _openForm(context, null),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(context.tr('添加'), style: const TextStyle(fontSize: 13)),
                      ),
                    ],
                  ),
                ),
              ),
              if (admin.error != null)
                LiquidGlass(
                  margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                  borderRadius: 20,
                  tint: OcColors.red,
                  padding: const EdgeInsets.all(10),
                  child: SizedBox(
                    width: double.infinity,
                    child: SelectableText(admin.error!, style: const TextStyle(color: OcColors.red, fontSize: 12)),
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => ref.read(modelAdminProvider.notifier).refresh(),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      _section(context.tr('自定义供应商'), '${custom.length}'),
                      if (custom.isEmpty)
                        _emptyCard(context.tr('还没有自定义供应商'), context.tr('添加 Base URL 和 API Key，自动拉取并选择模型'))
                      else
                        for (final p in custom)
                          _ProviderTile(
                            provider: p,
                            config: admin.customConfig[p.id],
                            onTap: () => _openForm(context, p),
                            onDelete: () => _confirmDelete(context, p),
                          ),
                      const SizedBox(height: 18),
                      _section(context.tr('内置供应商'), '${builtin.length}'),
                      for (final p in builtin) _BuiltinProviderTile(provider: p),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title, String count) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
        child: Row(
          children: [
            Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: OcColors.muted)),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: OcColors.surfaceHigh, borderRadius: BorderRadius.circular(999)),
              child: Text(count, style: const TextStyle(fontSize: 10.5, color: OcColors.muted)),
            ),
          ],
        ),
      );

  Widget _emptyCard(String title, String subtitle) => LiquidGlass(
        borderRadius: 24,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
        child: Column(
          children: [
            const Icon(Icons.hub_outlined, size: 32, color: OcColors.muted),
            const SizedBox(height: 10),
            Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: OcColors.muted, fontSize: 12, height: 1.4)),
          ],
        ),
      );

  Future<void> _openForm(BuildContext context, OcProviderInfo? provider) async {
    final admin = ref.read(modelAdminProvider);
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProviderFormPage(
          provider: provider,
          config: provider == null ? null : admin.customConfig[provider.id],
        ),
      ),
    );
    if (ok == true && mounted) {
      await ref.read(modelAdminProvider.notifier).refresh();
    }
  }

  Future<void> _confirmDelete(BuildContext context, OcProviderInfo provider) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: OcColors.surfaceSolid,
        title: Text(context.tr('删除供应商？')),
        content: Text(
            context.tx('将移除「${provider.name}」及其 ${provider.models.length} 个模型配置。',
                'This removes “${provider.name}” and its ${provider.models.length} model configs.'),
            style: const TextStyle(color: OcColors.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('取消'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: OcColors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('删除')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(modelAdminProvider.notifier).deleteProvider(provider.id);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tx('删除失败: $e', 'Delete failed: $e'))));
      }
    }
  }
}

class _ProviderTile extends StatelessWidget {
  const _ProviderTile({
    required this.provider,
    required this.config,
    required this.onTap,
    required this.onDelete,
  });

  final OcProviderInfo provider;
  final Map<String, dynamic>? config;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final baseUrl = provider.baseURL ?? ((config?['options'] as Map?)?['baseURL']?.toString() ?? '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LiquidGlass(
        borderRadius: 24,
        interactive: true,
        tint: OcColors.accent,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              Feel.tap();
              onTap();
            },
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          OcColors.accent.withValues(alpha: 0.30),
                          OcColors.accent.withValues(alpha: 0.10),
                          Colors.white.withValues(alpha: 0.06),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 0.8),
                    ),
                    child: Icon(Icons.hub_rounded, size: 19, color: OcColors.accent),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(provider.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: OcColors.green.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(context.tr('自定义'), style: const TextStyle(fontSize: 10, color: OcColors.green)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.tx('${provider.models.length} 个模型${baseUrl.isEmpty ? '' : ' · $baseUrl'}',
                            '${provider.models.length} models${baseUrl.isEmpty ? '' : ' · $baseUrl'}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: OcColors.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: context.tr('删除'),
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 19, color: OcColors.muted),
                ),
                const Icon(Icons.chevron_right_rounded, color: OcColors.muted),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _BuiltinProviderTile extends StatelessWidget {
  const _BuiltinProviderTile({required this.provider});

  final OcProviderInfo provider;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LiquidGlass(
        borderRadius: 22,
        interactive: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () {
              Feel.tap();
              _showModels(context);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
              child: Row(
                children: [
                  const Icon(Icons.cloud_outlined, size: 18, color: OcColors.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(provider.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ),
                  Text(context.tx('${provider.models.length} 个模型', '${provider.models.length} models'),
                      style: const TextStyle(color: OcColors.muted, fontSize: 11.5)),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right_rounded, size: 18, color: OcColors.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showModels(BuildContext context) {
    showGlassSheet<void>(
      context,
      height: MediaQuery.of(context).size.height * 0.62,
      child: Builder(builder: (context) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Icon(Icons.cloud_outlined, size: 18, color: OcColors.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(context.tx('${provider.name} · ${provider.models.length} 个模型', '${provider.name} · ${provider.models.length} models'),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: provider.models.length,
                itemBuilder: (context, index) {
                  final m = provider.models[index];
                  return ListTile(
                    dense: true,
                    title: Text(m.name.isEmpty ? m.id : m.name, style: const TextStyle(fontSize: 13.5)),
                    subtitle: Text(
                      [
                        m.id,
                        if (m.attachment) context.tr('识图'),
                        if (m.reasoning) context.tr('思考'),
                        if (m.contextLimit > 0) formatTokens(m.contextLimit),
                      ].join(' · '),
                      style: const TextStyle(fontSize: 11.5, color: OcColors.muted),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProviderFormPage extends ConsumerStatefulWidget {
  const ProviderFormPage({super.key, this.provider, this.config});

  final OcProviderInfo? provider;
  final Map<String, dynamic>? config;

  @override
  ConsumerState<ProviderFormPage> createState() => _ProviderFormPageState();
}

class _ProviderFormPageState extends ConsumerState<ProviderFormPage> {
  final _name = TextEditingController();
  final _id = TextEditingController();
  final _baseUrl = TextEditingController();
  final _apiKey = TextEditingController();
  bool _idTouched = false;
  late String _npm;
  final Map<String, Map<String, dynamic>> _models = {};
  bool _fetching = false;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.provider != null;

  @override
  void initState() {
    super.initState();
    final p = widget.provider;
    final c = widget.config ?? const <String, dynamic>{};
    final options = (c['options'] as Map?)?.cast<String, dynamic>() ?? const {};
    _name.text = p?.name ?? '';
    _id.text = p?.id ?? '';
    _baseUrl.text = p?.baseURL ?? (options['baseURL']?.toString() ?? '');
    _npm = c['npm']?.toString() ?? '@ai-sdk/openai-compatible';
    final rawModels = (c['models'] as Map?)?.cast<String, dynamic>() ?? const {};
    for (final e in rawModels.entries) {
      if (e.value is Map) _models[e.key] = (e.value as Map).cast<String, dynamic>();
    }
    if (p != null && _models.isEmpty) {
      for (final m in p.models) {
        _models[m.id] = {
          'name': m.name,
          'attachment': m.attachment,
          'reasoning': m.reasoning,
          'limit': {'context': m.contextLimit, 'output': m.outputLimit},
        };
      }
    }
    _name.addListener(_syncId);
  }

  void _syncId() {
    if (_isEdit || _idTouched) return;
    final slug = _name.text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    _id.text = slug.isEmpty ? '' : 'custom-$slug';
  }

  @override
  void dispose() {
    _name.removeListener(_syncId);
    _name.dispose();
    _id.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: OcBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 8, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(_isEdit ? context.tr('编辑供应商') : context.tr('添加供应商'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ),
                    TextButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(context.tr('保存'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(14, 6, 14, 24 + MediaQuery.of(context).viewInsets.bottom),
                  children: [
                    if (_error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: OcColors.red.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: OcColors.red.withValues(alpha: 0.3)),
                        ),
                        child: SelectableText(_error!, style: const TextStyle(color: OcColors.red, fontSize: 12)),
                      ),
                    _card(context.tr('基本信息'), [
                      _field(_name, context.tr('显示名称'), hint: context.tr('例如：我的中转站')),
                      const SizedBox(height: 10),
                      _field(
                        _id,
                        context.tr('供应商 ID'),
                        hint: 'custom-xxx',
                        enabled: !_isEdit,
                        onChanged: (_) => _idTouched = true,
                        helper: context.tr('保存后用作 providerID，仅支持小写字母、数字和 -'),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: _npm,
                        decoration: InputDecoration(labelText: context.tr('接口协议')),
                        items: [
                          DropdownMenuItem(
                              value: '@ai-sdk/openai-compatible',
                              child: Text(context.tr('OpenAI 兼容 (/chat/completions)'),
                                  style: const TextStyle(fontSize: 13))),
                          const DropdownMenuItem(
                              value: '@ai-sdk/openai',
                              child: Text('OpenAI Responses', style: TextStyle(fontSize: 13))),
                          const DropdownMenuItem(
                              value: '@ai-sdk/anthropic',
                              child: Text('Anthropic Messages', style: TextStyle(fontSize: 13))),
                          const DropdownMenuItem(
                              value: '@ai-sdk/google',
                              child: Text('Google Gemini', style: TextStyle(fontSize: 13))),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _npm = v);
                        },
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _card(context.tr('连接配置'), [
                      _field(_baseUrl, 'Base URL', hint: 'https://api.example.com/v1'),
                      const SizedBox(height: 10),
                      _field(
                        _apiKey,
                        'API Key',
                        hint: _isEdit ? context.tr('留空则保持原有 Key') : 'sk-…',
                        obscure: true,
                        helper: context.tr('仅保存在本机 OpenCode 配置中'),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _card(context.tr('模型'), [
                      Row(
                        children: [
                          Expanded(
                            child: Text(context.tx('已加入 ${_models.length} 个模型', '${_models.length} models added'),
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 10)),
                            onPressed: _fetching ? null : _fetchModels,
                            icon: _fetching
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.cloud_download_outlined, size: 17),
                            label: Text(_fetching ? context.tr('获取中…') : context.tr('获取模型'),
                                style: const TextStyle(fontSize: 12.5)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_models.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(context.tr('填写 Base URL 和 API Key 后点击「获取模型」，或手动添加。'),
                              style: const TextStyle(color: OcColors.muted, fontSize: 12)),
                        )
                      else
                        for (final entry in _models.entries)
                          _modelRow(entry.key, entry.value),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _addManualModel,
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: Text(context.tr('手动添加模型'), style: const TextStyle(fontSize: 12.5)),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(String title, List<Widget> children) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: OcColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: OcColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: OcColors.muted)),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    String? helper,
    bool obscure = false,
    bool enabled = true,
    ValueChanged<String>? onChanged,
  }) =>
      TextField(
        controller: controller,
        enabled: enabled,
        obscureText: obscure,
        onChanged: onChanged,
        decoration: InputDecoration(labelText: label, hintText: hint, helperText: helper, helperMaxLines: 2),
        style: const TextStyle(fontSize: 13.5),
      );

  Widget _modelRow(String id, Map<String, dynamic> cfg) {
    final caps = <String>[];
    if (cfg['attachment'] == true) caps.add(context.tr('识图'));
    if (cfg['reasoning'] == true) caps.add(context.tr('思考'));
    final limit = (cfg['limit'] as Map?)?.cast<String, dynamic>();
    final ctx = (limit?['context'] as num?)?.toInt() ?? 0;
    if (ctx > 0) caps.add(formatTokens(ctx));
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _editModel(id),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          child: Row(
            children: [
              Icon(Icons.smart_toy_outlined, size: 16, color: OcColors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cfg['name']?.toString().isNotEmpty == true ? cfg['name'].toString() : id,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    Text([id, ...caps].join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: OcColors.muted)),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 17,
                tooltip: context.tr('移除'),
                onPressed: () => setState(() => _models.remove(id)),
                icon: const Icon(Icons.close_rounded, color: OcColors.muted),
              ),
              const Icon(Icons.chevron_right_rounded, size: 18, color: OcColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _fetchModels() async {
    final base = _baseUrl.text.trim();
    if (base.isEmpty) {
      setState(() => _error = context.tr('请先填写 Base URL'));
      return;
    }
    final api = ref.read(apiProvider);
    if (api == null) return;
    setState(() {
      _fetching = true;
      _error = null;
    });
    try {
      final oldKey = ((widget.config?['options'] as Map?)?['apiKey'] ?? '').toString();
      final key = _apiKey.text.trim().isEmpty ? oldKey : _apiKey.text.trim();
      final ids = await api.fetchRemoteModels(base, key);
      if (!mounted) return;
      final picked = await showGlassSheet<List<String>>(
        context,
        height: MediaQuery.of(context).size.height * 0.72,
        child: _ModelPickerSheet(ids: ids, selected: _models.keys.toSet()),
      );
      if (picked == null || !mounted) return;
      setState(() {
        for (final id in picked) {
          _models.putIfAbsent(id, () => {'name': id});
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _addManualModel() async {
    final controller = TextEditingController();
    final id = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: OcColors.surfaceSolid,
        title: Text(context.tr('手动添加模型')),
        content: TextField(controller: controller, autofocus: true, decoration: InputDecoration(hintText: context.tr('模型 ID，例如 gpt-4o'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('取消'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: Text(context.tr('添加')),
            ),
        ],
      ),
    );
    controller.dispose();
    if (id == null || id.isEmpty) return;
    setState(() => _models[id] = {'name': id});
    await _editModel(id);
  }

  Future<void> _editModel(String id) async {
    final updated = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => ModelEditPage(modelID: id, config: _models[id] ?? {'name': id})),
    );
    if (updated != null && mounted) setState(() => _models[id] = updated);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final id = _id.text.trim();
    final baseUrl = _baseUrl.text.trim();
    if (name.isEmpty || id.isEmpty || baseUrl.isEmpty) {
      setState(() => _error = context.tr('请填写显示名称、供应商 ID 和 Base URL'));
      return;
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9-_]*$').hasMatch(id)) {
      setState(() => _error = context.tr('供应商 ID 只能包含小写字母、数字、- 和 _'));
      return;
    }
    if (_models.isEmpty) {
      setState(() => _error = context.tr('请至少添加一个模型'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(modelAdminProvider.notifier).saveProvider(
            originalId: widget.provider?.id,
            id: id,
            name: name,
            baseUrl: baseUrl,
            apiKey: _apiKey.text,
            npm: _npm,
            models: _models,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _ModelPickerSheet extends StatefulWidget {
  const _ModelPickerSheet({required this.ids, required this.selected});

  final List<String> ids;
  final Set<String> selected;

  @override
  State<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<_ModelPickerSheet> {
  late final Set<String> _picked = {...widget.selected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = _query.isEmpty ? widget.ids : widget.ids.where((e) => e.toLowerCase().contains(_query.toLowerCase())).toList();
    return SafeArea(
      top: false,
      child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(context.tx('选择要加入的模型（${widget.ids.length}）', 'Select models to add (${widget.ids.length})'),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (_picked.length == widget.ids.length) {
                          _picked.clear();
                        } else {
                          _picked.addAll(widget.ids);
                        }
                      });
                    },
                    child: Text(_picked.length == widget.ids.length ? context.tr('全不选') : context.tr('全选'),
                        style: const TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                onChanged: (v) => setState(() => _query = v.trim()),
                decoration: InputDecoration(hintText: context.tr('搜索模型'), prefixIcon: const Icon(Icons.search_rounded, size: 19)),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final id = filtered[index];
                  final on = _picked.contains(id);
                  return CheckboxListTile(
                    dense: true,
                    value: on,
                    title: Text(id, style: const TextStyle(fontSize: 13)),
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (v) => setState(() => v == true ? _picked.add(id) : _picked.remove(id)),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, _picked.toList()),
                  child: Text(context.tx('加入所选（${_picked.length}）', 'Add selected (${_picked.length})')),
                ),
              ),
            ),
          ],
        ),
    );
  }
}

class ModelEditPage extends StatefulWidget {
  const ModelEditPage({super.key, required this.modelID, required this.config});

  final String modelID;
  final Map<String, dynamic> config;

  @override
  State<ModelEditPage> createState() => _ModelEditPageState();
}

class _ModelEditPageState extends State<ModelEditPage> {
  late final TextEditingController _name;
  late final TextEditingController _context;
  late final TextEditingController _output;
  late final TextEditingController _costIn;
  late final TextEditingController _costOut;
  late final TextEditingController _efforts;
  late bool _attachment;
  late bool _reasoning;
  late bool _toolcall;

  @override
  void initState() {
    super.initState();
    final c = widget.config;
    final limit = (c['limit'] as Map?)?.cast<String, dynamic>() ?? const {};
    final cost = (c['cost'] as Map?)?.cast<String, dynamic>() ?? const {};
    _name = TextEditingController(text: c['name']?.toString() ?? widget.modelID);
    _context = TextEditingController(text: _fmt((limit['context'] as num?)?.toInt() ?? 0));
    _output = TextEditingController(text: _fmt((limit['output'] as num?)?.toInt() ?? 0));
    _costIn = TextEditingController(text: (cost['input'] ?? '').toString());
    _costOut = TextEditingController(text: (cost['output'] ?? '').toString());
    final modalities = (c['modalities'] as Map?)?.cast<String, dynamic>() ?? const {};
    final modalityInput = ((modalities['input'] as List?) ?? const []).map((e) => '$e').toList();
    _attachment = c['attachment'] == true || modalityInput.contains('image');
    _reasoning = c['reasoning'] == true;
    _toolcall = c['toolcall'] != false;
    final opts = (c['reasoning_options'] as List?) ?? const [];
    final efforts = <String>[];
    for (final o in opts) {
      if (o is Map && o['type'] == 'effort' && o['values'] is List) {
        efforts.addAll((o['values'] as List).map((e) => '$e'));
      }
    }
    _efforts = TextEditingController(text: efforts.join(','));
  }

  @override
  void dispose() {
    for (final c in [_name, _context, _output, _costIn, _costOut, _efforts]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _fmt(int n) => n <= 0 ? '' : n.toString();
  static int _parse(String text) {
    final t = text.trim().toLowerCase();
    if (t.isEmpty) return 0;
    final mult = t.endsWith('m') ? 1000000 : (t.endsWith('k') ? 1000 : 1);
    final numStr = t.endsWith('k') || t.endsWith('m') ? t.substring(0, t.length - 1) : t;
    final v = double.tryParse(numStr);
    return v == null ? 0 : (v * mult).round();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: OcBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 8, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(context.tr('模型配置'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ),
                    TextButton(
                      onPressed: _save,
                      child: Text(context.tr('保存'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(14, 6, 14, 24 + MediaQuery.of(context).viewInsets.bottom),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: OcColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: OcColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.smart_toy_outlined, size: 18, color: OcColors.accent),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SelectableText(widget.modelID,
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _name,
                            decoration: InputDecoration(labelText: context.tr('显示名称')),
                            style: const TextStyle(fontSize: 13.5),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _context,
                            keyboardType: TextInputType.text,
                            decoration: InputDecoration(labelText: context.tr('上下文长度'), hintText: context.tr('例如 128k / 200000')),
                            style: const TextStyle(fontSize: 13.5),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final preset in const [32768, 65536, 131072, 200000, 262144, 1000000])
                                ActionChip(
                                  label: Text(formatTokens(preset), style: const TextStyle(fontSize: 11)),
                                  backgroundColor: OcColors.surfaceHigh,
                                  side: const BorderSide(color: OcColors.border),
                                  onPressed: () => setState(() => _context.text = '$preset'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _output,
                            keyboardType: TextInputType.text,
                            decoration: InputDecoration(labelText: context.tr('最大输出长度'), hintText: context.tr('例如 32k / 8192')),
                            style: const TextStyle(fontSize: 13.5),
                          ),
                          const SizedBox(height: 6),
                          Text(context.tr('能力'), style: const TextStyle(fontSize: 12, color: OcColors.muted)),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(context.tr('识图（图片输入）'), style: const TextStyle(fontSize: 13.5)),
                            subtitle: Text(context.tr('支持发送图片给该模型'),
                                style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
                            value: _attachment,
                            onChanged: (v) => setState(() => _attachment = v),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(context.tr('思考（推理）'), style: const TextStyle(fontSize: 13.5)),
                            subtitle: Text(context.tr('显示并保留思考过程'),
                                style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
                            value: _reasoning,
                            onChanged: (v) => setState(() => _reasoning = v),
                          ),
                          if (_reasoning)
                            TextField(
                              controller: _efforts,
                              decoration: InputDecoration(
                                labelText: context.tr('思考强度档位'),
                                hintText: context.tr('low,medium,high（留空使用默认）'),
                              ),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(context.tr('工具调用'), style: const TextStyle(fontSize: 13.5)),
                            subtitle: Text(context.tr('允许模型调用 bash/读写文件等工具'),
                                style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
                            value: _toolcall,
                            onChanged: (v) => setState(() => _toolcall = v),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _costIn,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(labelText: context.tr('输入价格 / 1M'), hintText: '0'),
                                  style: const TextStyle(fontSize: 13.5),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _costOut,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(labelText: context.tr('输出价格 / 1M'), hintText: '0'),
                                  style: const TextStyle(fontSize: 13.5),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                          context.tr('上下文长度影响 OpenCode 的压缩与用量显示；识图和思考能力会影响模型选择器标签。'),
                          style: const TextStyle(color: OcColors.muted, fontSize: 11.5, height: 1.4)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _save() {
    final contextLen = _parse(_context.text);
    final outputLen = _parse(_output.text);
    final costIn = double.tryParse(_costIn.text.trim()) ?? 0;
    final costOut = double.tryParse(_costOut.text.trim()) ?? 0;
    final next = <String, dynamic>{
      ...widget.config,
      'name': _name.text.trim().isEmpty ? widget.modelID : _name.text.trim(),
      'attachment': _attachment,
      'reasoning': _reasoning,
      'toolcall': _toolcall,
    };
    final existingModalities = (next['modalities'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final modalityInput = ((existingModalities['input'] as List?) ?? const []).map((e) => '$e').toList();
    if (_attachment) {
      if (!modalityInput.contains('text')) modalityInput.insert(0, 'text');
      if (!modalityInput.contains('image')) modalityInput.add('image');
    } else {
      modalityInput.remove('image');
    }
    if (modalityInput.isEmpty) {
      next.remove('modalities');
    } else {
      next['modalities'] = {...existingModalities, 'input': modalityInput};
    }
    if (contextLen > 0 || outputLen > 0) {
      next['limit'] = {
        if (contextLen > 0) 'context': contextLen,
        if (outputLen > 0) 'output': outputLen,
      };
    } else {
      next.remove('limit');
    }
    if (costIn > 0 || costOut > 0) {
      next['cost'] = {'input': costIn, 'output': costOut};
    } else {
      next.remove('cost');
    }
    if (!_reasoning) {
      next.remove('reasoning_options');
    } else {
      final values = _efforts.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      if (values.isNotEmpty) {
        next['reasoning_options'] = [
          {'type': 'effort', 'values': values}
        ];
      } else {
        next.remove('reasoning_options');
      }
    }
    Navigator.of(context).pop(next);
  }
}

String formatTokens(int n) {
  if (n <= 0) return '';
  if (n >= 1000000) {
    final v = n / 1000000;
    return '${v == v.roundToDouble() ? v.round() : v.toStringAsFixed(1)}M';
  }
  if (n >= 1000) {
    final v = n / 1000;
    return '${v == v.roundToDouble() ? v.round() : v.toStringAsFixed(1)}k';
  }
  return '$n';
}
