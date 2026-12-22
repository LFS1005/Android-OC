import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../debug/diag.dart';
import '../l10n/app_strings.dart';
import '../state/appearance_state.dart';
import '../state/server_state.dart';
import '../theme/app_theme.dart';

class DebugPage extends ConsumerStatefulWidget {
  const DebugPage({super.key});

  @override
  ConsumerState<DebugPage> createState() => _DebugPageState();
}

class _DebugPageState extends ConsumerState<DebugPage> {
  Map<String, dynamic> _diag = const {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final diag = await runtimeDiagnostics();
    if (mounted) setState(() => _diag = diag);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appearanceProvider);
    final server = ref.watch(serverProvider);
    final runtimeLogs = _diag['logs'] is List ? (_diag['logs'] as List).map((e) => '$e').toList() : <String>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('调试')),
        actions: [
          IconButton(
            tooltip: context.tr('刷新'),
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'copy') {
                final text = [
                  '== diag ==',
                  _diag.entries.map((e) => '${e.key}: ${e.key == 'logs' ? '(${runtimeLogs.length} lines)' : e.value}').join('\n'),
                  '',
                  '== runtime logs ==',
                  ...runtimeLogs,
                  '',
                  '== app logs ==',
                  ...appLogs.value,
                ].join('\n');
                await Clipboard.setData(ClipboardData(text: text));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('已复制全部调试信息'))));
                }
              } else if (value == 'clear') {
                clearAppLogs();
                setState(() {});
              }
            },
            itemBuilder: (menuContext) => [
              PopupMenuItem(value: 'copy', child: Text(menuContext.tr('复制全部'))),
              PopupMenuItem(value: 'clear', child: Text(menuContext.tr('清空应用日志'))),
            ],
          ),
        ],
      ),
      body: OcBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          children: [
            _section(
              context.tr('运行状态'),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: OcColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: OcColors.border),
                ),
                child: SelectableText(
                  _summary(server),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11, height: 1.5, color: OcColors.text),
                ),
              ),
            ),
            _section(
              context.tx('容器日志（${runtimeLogs.length}）', 'Container logs (${runtimeLogs.length})'),
              _logBox(runtimeLogs.isEmpty ? context.tr('（暂无）') : runtimeLogs.join('\n'), OcColors.amber),
            ),
            ValueListenableBuilder<List<String>>(
              valueListenable: appLogs,
              builder: (context, logs, _) => _section(
                context.tx('应用日志（${logs.length}）', 'App logs (${logs.length})'),
                _logBox(logs.isEmpty ? context.tr('（暂无）') : logs.join('\n'), OcColors.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _summary(ServerState server) {
    final b = StringBuffer();
    b.writeln('server.ready: ${server.ready}  mode: ${server.mode.name}  phase: ${server.phase}');
    b.writeln('server.version: ${server.version ?? '-'}  url: ${server.remoteUrl}');
    b.writeln('server.message: ${server.message}');
    if (server.error != null) b.writeln('server.error: ${server.error}');
    for (final e in _diag.entries) {
      if (e.key == 'logs') continue;
      b.writeln('${e.key}: ${e.value}');
    }
    return b.toString().trimRight();
  }

  Widget _section(String title, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: OcColors.muted)),
            ),
            child,
          ],
        ),
      );

  Widget _logBox(String text, Color accent) => Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 80, maxHeight: 420),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: OcColors.code,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: SingleChildScrollView(
          reverse: true,
          child: SelectableText(
            text,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, height: 1.45, color: OcColors.muted),
          ),
        ),
      );
}
