import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../feel/feel.dart';
import '../l10n/app_strings.dart';
import '../state/appearance_state.dart';
import '../state/catalog_state.dart';
import '../state/sessions_state.dart';
import '../theme/app_theme.dart';
import 'chat_page.dart';
import 'debug_page.dart';
import 'liquid_glass.dart';
import 'settings_sheet.dart';
import 'terminal_page.dart';

class SessionsPage extends ConsumerStatefulWidget {
  const SessionsPage({super.key});

  @override
  ConsumerState<SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends ConsumerState<SessionsPage> {
  final _search = TextEditingController();
  String _query = '';
  double _topHeight = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appearanceProvider);
    ref.watch(catalogProvider);
    final sessions = ref.watch(sessionsProvider);
    final filtered = _query.isEmpty
        ? sessions.sessions
        : sessions.sessions
            .where((s) =>
                s.title.toLowerCase().contains(_query.toLowerCase()) ||
                s.directory.toLowerCase().contains(_query.toLowerCase()))
            .toList();
    return Scaffold(
      body: OcBackdrop(
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: RefreshIndicator(
                  onRefresh: () => ref.read(sessionsProvider.notifier).refresh(),
                  child: filtered.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(14, _topHeight + 28, 14, 24),
                          children: [
                            if (sessions.loading)
                              const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
                            else ...[
                              Center(
                                child: LiquidGlass(
                                  borderRadius: 999,
                                  padding: const EdgeInsets.all(18),
                                  child: Icon(Icons.forum_outlined,
                                      size: 34, color: OcColors.accent.withValues(alpha: 0.9)),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Center(
                                child: Text(
                                  _query.isEmpty ? context.tr('还没有会话') : context.tr('没有匹配的会话'),
                                  style: const TextStyle(color: OcColors.muted, fontSize: 14),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Center(
                                child: Text(context.tr('点击右下角 + 开始新对话'),
                                    style: const TextStyle(color: OcColors.muted, fontSize: 12)),
                              ),
                            ],
                          ],
                        )
                      : ListView(
                          padding: EdgeInsets.fromLTRB(14, _topHeight + 4, 14, 110),
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: _sessionGroups(filtered, sessions.statuses),
                        ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _MeasureSize(
                  onChange: (size) {
                    if ((size.height - _topHeight).abs() > 0.5 && mounted) {
                      setState(() => _topHeight = size.height);
                    }
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                        child: LiquidGlass(
                          borderRadius: 28,
                          blur: 16,
                          fillAlpha: 0.55,
                          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Color(0xFF8FD0FF), OcColors.accent, OcColors.accentDeep],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: OcColors.accent.withValues(alpha: 0.35),
                                      blurRadius: 14,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Icon(Icons.terminal_rounded, size: 19, color: OcColors.onAccent),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('AndOC', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                                    Text(context.tr('会话'), style: const TextStyle(color: OcColors.muted, fontSize: 11.5)),
                                  ],
                                ),
                              ),
                              _headerAction(
                                icon: Icons.terminal_rounded,
                                tooltip: context.tr('终端'),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(builder: (_) => const TerminalPage()),
                                ),
                              ),
                              _headerAction(
                                icon: Icons.bug_report_outlined,
                                tooltip: context.tr('调试'),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(builder: (_) => const DebugPage()),
                                ),
                              ),
                              _headerAction(
                                icon: Icons.refresh_rounded,
                                tooltip: context.tr('刷新'),
                                onTap: sessions.loading ? null : () => ref.read(sessionsProvider.notifier).refresh(),
                              ),
                              _headerAction(
                                icon: Icons.settings_outlined,
                                tooltip: context.tr('设置'),
                                onTap: () => _openSettings(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                        child: LiquidGlass(
                          borderRadius: 999,
                          blur: 16,
                          fillAlpha: 0.55,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: TextField(
                            controller: _search,
                            onChanged: (v) => setState(() => _query = v.trim()),
                            decoration: InputDecoration(
                              hintText: context.tr('搜索会话或目录'),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 12),
                              prefixIcon: const Icon(Icons.search_rounded, size: 20),
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      icon: const Icon(Icons.close_rounded, size: 18),
                                      onPressed: () {
                                        _search.clear();
                                        setState(() => _query = '');
                                      },
                                    ),
                            ),
                          ),
                        ),
                      ),
                      if (sessions.error != null)
                        LiquidGlass(
                          margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                          borderRadius: 22,
                          blur: 16,
                          tint: OcColors.red,
                          padding: const EdgeInsets.all(12),
                          child: SizedBox(
                            width: double.infinity,
                            child: Text(sessions.error!, style: const TextStyle(color: OcColors.red, fontSize: 12)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: LiquidGlass(
        borderRadius: 999,
        blur: 8,
        interactive: true,
        tint: OcColors.accent,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: sessions.creating ? null : _newSession,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    OcColors.accent.withValues(alpha: 0.85),
                    OcColors.accentDeep.withValues(alpha: 0.78),
                  ],
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (sessions.creating)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: OcColors.onAccent),
                    )
                  else
                    Icon(Icons.add_rounded, size: 21, color: OcColors.onAccent),
                  const SizedBox(width: 8),
                  Text(context.tr('新对话'),
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: OcColors.onAccent)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _headerAction({required IconData icon, required String tooltip, VoidCallback? onTap}) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 20,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 20, color: onTap == null ? OcColors.ghost : OcColors.text),
        ),
      ),
    );
  }

  List<Widget> _sessionGroups(List<OcSession> list, Map<String, String> statuses) {
    final widgets = <Widget>[];
    String? current;
    for (final session in list) {
      final group = _groupOf(session.updated);
      if (group != current) {
        current = group;
        widgets.add(Padding(
          padding: EdgeInsets.fromLTRB(4, widgets.isEmpty ? 4 : 14, 4, 8),
          child: Row(
            children: [
              Text(group, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: OcColors.muted)),
              const SizedBox(width: 6),
              Expanded(child: Container(height: 1, color: OcColors.border.withValues(alpha: 0.6))),
            ],
          ),
        ));
      }
      widgets.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _SessionTile(
          session: session,
          status: statuses[session.id] ?? 'idle',
          onTap: () => _openSession(session),
          onRename: () => _rename(session),
          onDelete: () => _delete(session),
        ),
      ));
    }
    return widgets;
  }

  static String _groupOf(int millis) {
    if (millis <= 0) return trg('更早', 'Earlier');
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(time.year, time.month, time.day);
    final diff = today.difference(day).inDays;
    if (diff <= 0) return trg('今天', 'Today');
    if (diff == 1) return trg('昨天', 'Yesterday');
    if (diff < 7) return trg('本周', 'This week');
    return trg('更早', 'Earlier');
  }

  void _openSettings(BuildContext context) {
    Feel.tap();
    showGlassSheet<void>(
      context,
      isScrollControlled: true,
      child: const SettingsSheet(),
    );
  }

  void _openSession(OcSession session) {
    Feel.tap();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatPage(sessionId: session.id)));
  }

  Future<void> _newSession() async {
    Feel.tap();
    final session = await ref.read(sessionsProvider.notifier).create();
    if (!mounted || session == null) return;
    _openSession(session);
  }

  Future<void> _rename(OcSession session) async {
    final controller = TextEditingController(text: session.title);
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: OcColors.surfaceSolid,
        title: Text(context.tr('重命名会话')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: context.tr('会话标题')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: Text(context.tr('保存'))),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.isEmpty) return;
    await ref.read(sessionsProvider.notifier).rename(session.id, title);
  }

  Future<void> _delete(OcSession session) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: OcColors.surfaceSolid,
        title: Text(context.tr('删除会话？')),
        content: Text(context.tx('“${session.title}” 及其消息将被永久删除。', '“${session.title}” and its messages will be permanently deleted.'), style: const TextStyle(color: OcColors.muted)),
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
    if (ok == true) await ref.read(sessionsProvider.notifier).delete(session.id);
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    required this.session,
    required this.status,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  final OcSession session;
  final String status;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final busy = status == 'busy' || status == 'retry';
    final color = busy ? OcColors.amber : OcColors.green;
    final tint = busy ? OcColors.amber : OcColors.accent;
    return LiquidGlass(
      borderRadius: 24,
      interactive: true,
      tint: tint,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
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
                        tint.withValues(alpha: 0.30),
                        tint.withValues(alpha: 0.10),
                        Colors.white.withValues(alpha: 0.06),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 0.8),
                  ),
                  child: Icon(busy ? Icons.autorenew_rounded : Icons.chat_bubble_outline_rounded,
                      size: 18, color: tint),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.title.isEmpty ? context.tr('未命名会话') : session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '${busy ? (status == 'retry' ? context.tr('重试中') : context.tr('运行中')) : context.tr('空闲')}'
                            '${session.reverted ? ' · ${context.tr('已撤回')}' : ''}'
                            '${session.modelLabel.isEmpty ? '' : ' · ${session.modelLabel}'}'
                            ' · ${session.directory.isEmpty ? context.tr('默认目录') : session.directory}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: OcColors.muted, fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(formatRelative(session.updated), style: const TextStyle(color: OcColors.muted, fontSize: 11)),
                  SizedBox(
                    width: 32,
                    height: 24,
                    child: PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      icon: const Icon(Icons.more_horiz_rounded, color: OcColors.muted),
                      onSelected: (v) => v == 'rename' ? onRename() : onDelete(),
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'rename', child: Text(context.tr('重命名'))),
                        PopupMenuItem(
                            value: 'delete',
                            child: Text(context.tr('删除'), style: const TextStyle(color: OcColors.red))),
                      ],
                    ),
                  ),
                ],
              ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({required this.onChange, required super.child});

  final ValueChanged<Size> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasureSize(onChange);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasureSize renderObject) {
    renderObject.onChange = onChange;
  }
}

class _RenderMeasureSize extends RenderProxyBox {
  _RenderMeasureSize(this.onChange);

  ValueChanged<Size> onChange;
  Size? _oldSize;

  @override
  void performLayout() {
    super.performLayout();
    final size = this.size;
    if (_oldSize == size) return;
    _oldSize = size;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(size));
  }
}
