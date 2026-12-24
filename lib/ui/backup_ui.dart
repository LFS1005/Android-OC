import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_strings.dart';
import '../runtime/backup_bridge.dart';
import '../state/backup_state.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

String backupErrorText(BuildContext context, Object error) {
  if (error is! BackupException) return '$error';
  return switch (error.code) {
    'not_ready' => context.tr('本机容器尚未初始化，请先启动一次完成解压'),
    'runtime_busy' => context.tr('容器正在启动或解压，请稍候再试'),
    'stop_timeout' => context.tr('停止本机容器超时，请稍候再试'),
    'paths_failed' => context.tr('无法读取应用存储路径'),
    'missing_metadata' => context.tr('所选文件不是 And OC 备份镜像'),
    'unsupported_format' => context.tr('备份镜像格式不受支持'),
    'missing_version' => context.tr('备份镜像缺少版本信息'),
    'missing_root' => context.tr('备份镜像缺少 /root 目录'),
    'missing_opencode' => context.tr('备份镜像缺少 OpenCode 运行时'),
    'open_failed' => context.tr('无法读取所选的备份镜像'),
    'busy' => context.tr('另一个备份或还原操作正在进行'),
    'unavailable' => context.tr('系统文件选择器不可用'),
    'export_failed' => context.tr('保存备份镜像失败'),
    'backup_failed' => context.tr('备份失败'),
    'restore_failed' => context.tr('还原容器失败'),
    'status_failed' => context.tr('无法读取容器状态'),
    'invalid' => context.tr('备份文件无效'),
    'remote_config' => context.tr('远端存储配置无效'),
    'remote_auth' => context.tr('远端存储认证失败'),
    'remote_not_found' => context.tr('远端备份文件不存在'),
    'remote_failed' => context.tr('无法连接远端存储'),
    _ => error.detail == null || error.detail!.isEmpty ? error.code : '${error.code}: ${error.detail}',
  };
}

String backupProgressLabel(BuildContext context, BackupProgress progress) {
  return switch (progress.stage) {
    'backup' => progress.total > 0
        ? context.tx('正在打包容器（${progress.done}/${progress.total} 项）',
            'Packing container (${progress.done} / ${progress.total} entries)')
        : context.tr('正在打包容器…'),
    'saving' => context.tr('正在保存备份镜像…'),
    'restore' => progress.fraction != null
        ? context.tx('正在还原容器（${(progress.fraction! * 100).round()}%）',
            'Restoring container (${(progress.fraction! * 100).round()}%)')
        : context.tr('正在还原容器…'),
    _ => '',
  };
}

Future<bool> _confirm(BuildContext context,
    {required String title, required String body, required String action, bool danger = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: OcColors.surfaceSolid,
      title: Text(title),
      content: Text(body, style: const TextStyle(color: OcColors.muted)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.tr('取消'))),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: OcColors.red, foregroundColor: Colors.white) : null,
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}

void _notice(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

String _protocolLabel(RemoteBackupProtocol protocol) => switch (protocol) {
      RemoteBackupProtocol.ftp => 'FTP',
      RemoteBackupProtocol.ftps => 'FTPS',
      RemoteBackupProtocol.webdav => 'WebDAV',
    };

String _remoteSummary(RemoteBackupConfig config) {
  final host = config.host.trim();
  final path = config.path.trim();
  return '${_protocolLabel(config.protocol)} · $host$path';
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String _formatTime(int millis) {
  if (millis <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(millis);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}

Future<bool> _openRemoteConfig(BuildContext context, WidgetRef ref) async {
  final config = await showModalBottomSheet<RemoteBackupConfig>(
    context: context,
    isScrollControlled: true,
    backgroundColor: OcColors.surfaceSolid,
    builder: (_) => _RemoteConfigSheet(initial: ref.read(remoteBackupConfigProvider)),
  );
  if (config == null) return false;
  await ref.read(remoteBackupConfigProvider.notifier).save(config);
  return config.configured;
}

Future<_BackupDestination?> _pickBackupDestination(BuildContext context, RemoteBackupConfig config) {
  return showModalBottomSheet<_BackupDestination>(
    context: context,
    backgroundColor: OcColors.surfaceSolid,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(context.tr('选择保存位置'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          ListTile(
            leading: Icon(Icons.save_alt_rounded, color: OcColors.accent),
            title: Text(context.tr('保存到本机文件')),
            subtitle: Text(context.tr('使用系统文件选择器保存 img 文件')),
            onTap: () => Navigator.pop(sheetContext, _BackupDestination.local),
          ),
          ListTile(
            leading: Icon(Icons.cloud_upload_outlined, color: OcColors.accent),
            title: Text(context.tr('保存到远端存储')),
            subtitle: Text(
              config.configured ? _remoteSummary(config) : context.tr('尚未配置远端存储'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => Navigator.pop(sheetContext, _BackupDestination.remote),
          ),
          const SizedBox(height: 6),
        ],
      ),
    ),
  );
}

Future<_RestoreSource?> _pickRestoreSource(BuildContext context, RemoteBackupConfig config) {
  return showModalBottomSheet<_RestoreSource>(
    context: context,
    backgroundColor: OcColors.surfaceSolid,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(context.tr('选择恢复来源'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          ListTile(
            leading: Icon(Icons.folder_open_rounded, color: OcColors.accent),
            title: Text(context.tr('从本机 img 文件')),
            subtitle: Text(context.tr('使用系统文件选择器选择备份镜像')),
            onTap: () => Navigator.pop(sheetContext, _RestoreSource.local),
          ),
          ListTile(
            leading: Icon(Icons.cloud_download_outlined, color: OcColors.accent),
            title: Text(context.tr('从远端存储选择 img')),
            subtitle: Text(
              config.configured ? _remoteSummary(config) : context.tr('尚未配置远端存储'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => Navigator.pop(sheetContext, _RestoreSource.remote),
          ),
          const SizedBox(height: 6),
        ],
      ),
    ),
  );
}

Future<void> runBackupFlow(BuildContext context, WidgetRef ref) async {
  if (ref.read(backupProvider).busy) return;
  final ok = await _confirm(
    context,
    title: context.tr('备份本机容器？'),
    body: context.tr('备份将先停止正在运行的本机容器，完成后自动重新启动；仅打包本机 Linux 容器的全部数据。'),
    action: context.tr('开始备份'),
  );
  if (!ok || !context.mounted) return;
  final destination = await _pickBackupDestination(context, ref.read(remoteBackupConfigProvider));
  if (!context.mounted) return;
  if (destination == null) {
    _notice(context, context.tr('备份已取消'));
    return;
  }
  try {
    if (destination == _BackupDestination.local) {
      final target = await ref.read(backupProvider.notifier).pickSaveTarget();
      if (!context.mounted) return;
      if (target == null) {
        _notice(context, context.tr('备份已取消'));
        return;
      }
      final name = await ref.read(backupProvider.notifier).backup(target);
      if (!context.mounted) return;
      if (name == null) {
        _notice(context, context.tr('备份已取消'));
      } else {
        _notice(context, context.tx('备份已保存：$name', 'Backup saved: $name'));
      }
      return;
    }

    var config = ref.read(remoteBackupConfigProvider);
    if (!config.configured) {
      final configured = await _openRemoteConfig(context, ref);
      if (!context.mounted) return;
      config = ref.read(remoteBackupConfigProvider);
      if (!configured || !config.configured) {
        _notice(context, context.tr('备份已取消'));
        return;
      }
    }
    final name = ref.read(backupProvider.notifier).newBackupName();
    final saved = await ref.read(backupProvider.notifier).backupRemote(config, name);
    if (!context.mounted) return;
    if (saved == null) {
      _notice(context, context.tr('备份已取消'));
    } else {
      _notice(context, context.tx('备份已保存到远端：$saved', 'Backup saved to remote: $saved'));
    }
  } catch (e) {
    if (!context.mounted) return;
    final message = backupErrorText(context, e);
    _notice(context, context.tx('备份失败：$message', 'Backup failed: $message'));
  }
}

Future<void> runRestoreFlow(BuildContext context, WidgetRef ref, {required bool autoStart}) async {
  if (ref.read(backupProvider).busy) return;
  final selectedSource = await _pickRestoreSource(context, ref.read(remoteBackupConfigProvider));
  if (!context.mounted) return;
  if (selectedSource == null) return;

  String? uri;
  RemoteBackupFile? remoteFile;
  RemoteBackupConfig? remoteConfig;
  try {
    if (selectedSource == _RestoreSource.local) {
      uri = await ref.read(backupProvider.notifier).pickImage();
    } else {
      var config = ref.read(remoteBackupConfigProvider);
      if (!config.configured) {
        final configured = await _openRemoteConfig(context, ref);
        if (!context.mounted) return;
        config = ref.read(remoteBackupConfigProvider);
        if (!configured || !config.configured) return;
      }
      if (!context.mounted) return;
      remoteConfig = config;
      remoteFile = await showModalBottomSheet<RemoteBackupFile>(
        context: context,
        isScrollControlled: true,
        backgroundColor: OcColors.surfaceSolid,
        builder: (_) => _RemoteImagePickerSheet(config: config),
      );
    }
  } catch (e) {
    if (!context.mounted) return;
    final message = backupErrorText(context, e);
    _notice(context, context.tx('还原失败：$message', 'Restore failed: $message'));
    return;
  }
  if (!context.mounted) return;
  if (uri == null && remoteFile == null) return;

  final ok = await _confirm(
    context,
    title: context.tr('确认还原容器？'),
    body: remoteFile != null
        ? context.tx(
            '当前操作会擦除已有的所有数据，并流式写入远端备份镜像，不会在本地保存临时 img 文件。',
            'This will erase all existing data and stream the remote backup image into the container without saving a temporary img file locally.',
          )
        : context.tr('当前操作会擦除已有的所有数据并写入备份的镜像'),
    action: context.tr('继续还原'),
    danger: true,
  );
  if (!ok || !context.mounted) return;
  try {
    if (remoteFile != null && remoteConfig != null) {
      await ref.read(backupProvider.notifier).restoreRemote(remoteConfig, remoteFile.name, autoStart: autoStart);
    } else {
      await ref.read(backupProvider.notifier).restore(uri!, autoStart: autoStart);
    }
    if (!context.mounted) return;
    _notice(context, context.tr('容器镜像已还原'));
  } catch (e) {
    if (!context.mounted) return;
    final message = backupErrorText(context, e);
    _notice(context, context.tx('还原失败：$message', 'Restore failed: $message'));
  }
}

enum _BackupDestination { local, remote }

enum _RestoreSource { local, remote }

class _RemoteImagePickerSheet extends ConsumerStatefulWidget {
  const _RemoteImagePickerSheet({required this.config});

  final RemoteBackupConfig config;

  @override
  ConsumerState<_RemoteImagePickerSheet> createState() => _RemoteImagePickerSheetState();
}

class _RemoteImagePickerSheetState extends ConsumerState<_RemoteImagePickerSheet> {
  late Future<List<RemoteBackupFile>> _files;

  @override
  void initState() {
    super.initState();
    _files = _load();
  }

  Future<List<RemoteBackupFile>> _load() =>
      ref.read(backupProvider.notifier).listRemoteImages(widget.config);

  void _reload() {
    setState(() => _files = _load());
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.62,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.tr('选择远端备份'),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                          _remoteSummary(widget.config),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: OcColors.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr('关闭'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: OcColors.border),
            Expanded(
              child: FutureBuilder<List<RemoteBackupFile>>(
                future: _files,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              backupErrorText(context, snapshot.error!),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: OcColors.muted),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: _reload,
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: Text(context.tr('重试')),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final files = snapshot.data ?? const <RemoteBackupFile>[];
                  if (files.isEmpty) {
                    return Center(
                      child: Text(context.tr('远端没有可还原的 img 文件'),
                          style: const TextStyle(color: OcColors.muted)),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: files.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, indent: 56, color: OcColors.border),
                    itemBuilder: (context, index) {
                      final file = files[index];
                      final time = _formatTime(file.modified);
                      final detail = [if (file.size > 0) _formatBytes(file.size), if (time.isNotEmpty) time].join(' · ');
                      return ListTile(
                        leading: const Icon(Icons.archive_outlined),
                        title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: detail.isEmpty ? null : Text(detail, style: const TextStyle(fontSize: 12)),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.pop(context, file),
                      );
                    },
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

class _RemoteConfigSheet extends StatefulWidget {
  const _RemoteConfigSheet({required this.initial});

  final RemoteBackupConfig initial;

  @override
  State<_RemoteConfigSheet> createState() => _RemoteConfigSheetState();
}

class _RemoteConfigSheetState extends State<_RemoteConfigSheet> {
  late RemoteBackupProtocol _protocol;
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _path;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late bool _insecure;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _protocol = initial.protocol;
    _host = TextEditingController(text: initial.host);
    _port = TextEditingController(text: '${initial.port}');
    _path = TextEditingController(text: initial.path);
    _username = TextEditingController(text: initial.username);
    _password = TextEditingController(text: initial.password);
    _insecure = initial.insecure;
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _path.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  int get _defaultPort => _protocol == RemoteBackupProtocol.webdav ? 443 : 21;

  void _selectProtocol(RemoteBackupProtocol next) {
    if (_protocol == next) return;
    final previousDefault = _defaultPort;
    final currentPort = int.tryParse(_port.text.trim());
    setState(() {
      _protocol = next;
      if (currentPort == null || currentPort == previousDefault) {
        _port.text = '${next == RemoteBackupProtocol.webdav ? 443 : 21}';
      }
    });
  }

  void _save() {
    final host = _host.text.trim();
    final path = _path.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 0;
    if (host.isEmpty) {
      setState(() => _error = context.tr('请填写服务器地址'));
      return;
    }
    if (port < 1 || port > 65535) {
      setState(() => _error = context.tr('端口无效'));
      return;
    }
    if (path.isEmpty) {
      setState(() => _error = context.tr('请填写远端目录'));
      return;
    }
    Navigator.pop(
      context,
      RemoteBackupConfig(
        protocol: _protocol,
        host: host,
        port: port,
        path: path,
        username: _username.text.trim(),
        password: _password.text,
        insecure: _insecure,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWebdav = _protocol == RemoteBackupProtocol.webdav;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(context.tr('远端存储设置'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                context.tr('备份和还原全程流式读写，不会在本地保存临时 img 文件。'),
                style: const TextStyle(fontSize: 12, color: OcColors.muted),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<RemoteBackupProtocol>(
                key: ValueKey(_protocol),
                initialValue: _protocol,
                decoration: InputDecoration(labelText: context.tr('协议')),
                items: RemoteBackupProtocol.values
                    .map((item) => DropdownMenuItem(
                          value: item,
                          child: Text(switch (item) {
                            RemoteBackupProtocol.ftp => 'FTP',
                            RemoteBackupProtocol.ftps => 'FTPS（TLS）',
                            RemoteBackupProtocol.webdav => 'WebDAV（HTTP / HTTPS）',
                          }),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) _selectProtocol(value);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _host,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: context.tr('服务器地址'),
                  hintText: isWebdav ? 'https://dav.example.com/dav' : 'ftp.example.com',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _port,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: context.tr('端口'), hintText: '$_defaultPort'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _path,
                      autocorrect: false,
                      decoration: InputDecoration(labelText: context.tr('远端目录'), hintText: '/oc-pocket-backups'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _username,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: context.tr('用户名'),
                  hintText: context.tr('匿名可留空'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: _obscure,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: context.tr('密码'),
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 19),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: _insecure,
                onChanged: (value) => setState(() => _insecure = value == true),
                title: Text(context.tr('忽略证书校验（自签名证书）'),
                    style: const TextStyle(fontSize: 13.5)),
              ),
              if (_error != null) ...[
                const SizedBox(height: 4),
                Text(_error!, style: const TextStyle(fontSize: 12.5, color: OcColors.red)),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(context.tr('取消')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _save,
                      child: Text(context.tr('保存')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BackupCard extends ConsumerWidget {
  const BackupCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(backupProvider);
    final remote = ref.watch(remoteBackupConfigProvider);
    final busy = progress.busy;
    return LiquidGlass(
      borderRadius: 24,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.inventory_2_outlined, size: 18, color: OcColors.accent),
              const SizedBox(width: 8),
              Text(context.tr('备份与还原'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: busy ? null : () => runBackupFlow(context, ref),
                  icon: const Icon(Icons.archive_outlined, size: 17),
                  label: Text(context.tr('备份容器'), style: const TextStyle(fontSize: 12.5)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: busy ? null : () => runRestoreFlow(context, ref, autoStart: false),
                  icon: const Icon(Icons.settings_backup_restore_rounded, size: 17),
                  label: Text(context.tr('从img还原'), style: const TextStyle(fontSize: 12.5)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              minimumSize: const Size(0, 32),
              alignment: Alignment.centerLeft,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: busy ? null : () => _openRemoteConfig(context, ref),
            child: Row(
              children: [
                const Icon(Icons.cloud_outlined, size: 15),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    remote.configured
                        ? context.tx('远端存储：${_remoteSummary(remote)}', 'Remote: ${_remoteSummary(remote)}')
                        : context.tr('配置远端存储'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          if (busy) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress.stage == 'backup' ? progress.fraction : null, minHeight: 3),
            const SizedBox(height: 6),
            Text(backupProgressLabel(context, progress),
                style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
          ],
        ],
      ),
    );
  }
}
