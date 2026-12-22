import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_strings.dart';
import '../state/appearance_state.dart';
import '../state/backup_state.dart';
import '../state/server_state.dart';
import '../theme/app_theme.dart';
import 'backup_ui.dart';
import 'debug_page.dart';
import 'liquid_glass.dart';
import 'permission_guide_page.dart';

class ConnectPage extends ConsumerStatefulWidget {
  const ConnectPage({super.key});

  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  late final TextEditingController _url;
  late final TextEditingController _password;
  bool _logsOpen = false;

  @override
  void initState() {
    super.initState();
    final server = ref.read(serverProvider);
    _url = TextEditingController(text: server.remoteUrl);
    _password = TextEditingController(text: server.password);
  }

  @override
  void dispose() {
    _url.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appearanceProvider);
    final server = ref.watch(serverProvider);
    final backup = ref.watch(backupProvider);
    if (_url.text.isEmpty && server.remoteUrl.isNotEmpty) _url.text = server.remoteUrl;
    if (_password.text.isEmpty && server.password.isNotEmpty) _password.text = server.password;
    final localBusy = server.loading && server.mode == ServerMode.local;
    final localActive = server.mode == ServerMode.local &&
        (server.phase == 'extracting' || server.phase == 'starting' || localBusy);
    return Scaffold(
      body: OcBackdrop(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 36, 20, 32),
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                        colors: [Color(0xFF8FD0FF), OcColors.accent, OcColors.accentDeep],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: OcColors.accent.withValues(alpha: 0.4),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Icon(Icons.terminal_rounded, color: OcColors.onAccent),
                  ),
                  const SizedBox(width: 14),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('And OC',
                          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 0.2)),
                      Text('OpenCode on your phone, lean by design',
                          style: TextStyle(color: OcColors.muted, fontSize: 13)),
                    ],
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: context.tr('调试'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const DebugPage()),
                    ),
                    icon: const Icon(Icons.bug_report_outlined, color: OcColors.muted),
                  ),
                ],
              ),
              const SizedBox(height: 30),
              if (server.error != null) ...[
                _ErrorBox(text: server.error!),
                const SizedBox(height: 14),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (pageContext) => PermissionGuidePage(
                        onDone: () => Navigator.of(pageContext).pop(),
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.shield_moon_rounded, size: 18),
                  label: Text(context.tr('后台运行权限（通知 / 电池 / 自启动）')),
                ),
              ),
              const SizedBox(height: 14),
              _Panel(
                title: context.tr('本机 Ubuntu 容器'),
                subtitle: context.tx('Ubuntu 24.04 · OpenCode · proot · 仅 arm64', 'Ubuntu 24.04 · OpenCode · proot · arm64 only'),
                icon: Icons.phone_android_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _PhaseChip(
                          phase: server.mode == ServerMode.local ? server.phase : 'idle',
                          message: server.mode == ServerMode.local ? server.message : '',
                        ),
                        const Spacer(),
                        if (server.version != null)
                          Text('v${server.version}',
                              style: const TextStyle(color: OcColors.muted, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: localActive || backup.busy ? null : () => ref.read(serverProvider.notifier).connectLocal(),
                        icon: localActive
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF061021)),
                              )
                            : const Icon(Icons.play_arrow_rounded),
                        label: Text(localActive
                            ? (server.message.isEmpty ? context.tr('正在准备容器…') : server.message)
                            : (server.phase == 'failed'
                                ? context.tr('重新启动本机容器')
                                : context.tr('启动本机容器'))),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: localActive || backup.busy
                            ? null
                            : () => runRestoreFlow(context, ref, autoStart: true),
                        icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
                        label: Text(context.tr('从img还原')),
                      ),
                    ),
                    if (backup.busy) ...[
                      const SizedBox(height: 10),
                      LinearProgressIndicator(value: backup.stage == 'restore' ? backup.fraction : null, minHeight: 3),
                      const SizedBox(height: 6),
                      Text(
                        backupProgressLabel(context, backup),
                        style: const TextStyle(color: OcColors.muted, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      context.tr('首次启动会解压内置 Ubuntu rootfs，约需 1–3 分钟；之后直接启动 OpenCode 服务（127.0.0.1:4097）。'),
                      style: const TextStyle(color: OcColors.muted, fontSize: 12, height: 1.5),
                    ),
                    if (server.logs.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () => setState(() => _logsOpen = !_logsOpen),
                        icon: Icon(_logsOpen ? Icons.expand_less : Icons.expand_more, size: 18),
                        label: Text(_logsOpen
                            ? context.tx('收起日志', 'Hide logs')
                            : context.tx('查看容器日志 (${server.logs.length})', 'View container logs (${server.logs.length})')),
                      ),
                      if (_logsOpen)
                        Container(
                          width: double.infinity,
                          constraints: const BoxConstraints(maxHeight: 190),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: OcColors.code,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: OcColors.border),
                          ),
                          child: SingleChildScrollView(
                            reverse: true,
                            child: SelectableText(
                              server.logs.join('\n'),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                color: OcColors.muted,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(context.tr('或连接远程 OpenCode 服务'),
                        style: TextStyle(color: OcColors.muted.withValues(alpha: 0.9), fontSize: 12)),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 18),
              _Panel(
                title: context.tr('远程服务'),
                subtitle: context.tr('在电脑上运行 opencode serve，手机通过局域网访问'),
                icon: Icons.lan_rounded,
                child: Column(
                  children: [
                    TextField(
                      controller: _url,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: context.tr('服务器地址'),
                        hintText: 'http://192.168.1.10:4096',
                        prefixIcon: const Icon(Icons.link_rounded, size: 20),
                      ),
                      onSubmitted: (_) => _connectRemote(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: context.tr('服务器密码（可选）'),
                        hintText: 'OPENCODE_SERVER_PASSWORD',
                        prefixIcon: const Icon(Icons.key_rounded, size: 20),
                      ),
                      onSubmitted: (_) => _connectRemote(),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: server.loading && server.mode == ServerMode.remote ? null : _connectRemote,
                        icon: server.loading && server.mode == ServerMode.remote
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.login_rounded),
                        label: Text(context.tr('连接远程服务')),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      context.tr('电脑端示例：opencode serve --hostname 0.0.0.0 --port 4096'),
                      style: const TextStyle(color: OcColors.muted, fontSize: 12),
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

  void _connectRemote() {
    FocusScope.of(context).unfocus();
    ref.read(serverProvider.notifier).connectRemote(_url.text, _password.text);
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      OcColors.accent.withValues(alpha: 0.34),
                      OcColors.accent.withValues(alpha: 0.12),
                      Colors.white.withValues(alpha: 0.06),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 0.8),
                ),
                child: Icon(icon, size: 20, color: OcColors.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(color: OcColors.muted, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _PhaseChip extends StatelessWidget {
  const _PhaseChip({required this.phase, required this.message});

  final String phase;
  final String message;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (phase) {
      'ready' => (context.tr('运行中'), OcColors.green),
      'extracting' => (context.tr('解压 rootfs'), OcColors.amber),
      'starting' => (context.tr('启动服务'), OcColors.amber),
      'failed' => (context.tr('启动失败'), OcColors.red),
      'stopped' => (context.tr('已停止'), OcColors.muted),
      _ => (context.tr('未启动'), OcColors.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: 24,
      tint: OcColors.red,
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: OcColors.red, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(text, style: const TextStyle(color: OcColors.red, fontSize: 13, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
