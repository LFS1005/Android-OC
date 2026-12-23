import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_strings.dart';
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
      backgroundColor: OcColors.surface,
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

Future<void> runBackupFlow(BuildContext context, WidgetRef ref) async {
  if (ref.read(backupProvider).busy) return;
  final ok = await _confirm(
    context,
    title: context.tr('备份本机容器？'),
    body: context.tr('备份将先停止正在运行的本机容器，完成后自动重新启动；仅打包本机 Linux 容器的全部数据。'),
    action: context.tr('开始备份'),
  );
  if (!ok || !context.mounted) return;
  try {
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
  } catch (e) {
    if (!context.mounted) return;
    final message = backupErrorText(context, e);
    _notice(context, context.tx('备份失败：$message', 'Backup failed: $message'));
  }
}

Future<void> runRestoreFlow(BuildContext context, WidgetRef ref, {required bool autoStart}) async {
  if (ref.read(backupProvider).busy) return;
  String? uri;
  try {
    uri = await ref.read(backupProvider.notifier).pickImage();
  } catch (e) {
    if (!context.mounted) return;
    final message = backupErrorText(context, e);
    _notice(context, context.tx('还原失败：$message', 'Restore failed: $message'));
    return;
  }
  if (uri == null || !context.mounted) return;
  final ok = await _confirm(
    context,
    title: context.tr('确认还原容器？'),
    body: context.tr('当前操作会擦除已有的所有数据并写入备份的镜像'),
    action: context.tr('继续还原'),
    danger: true,
  );
  if (!ok || !context.mounted) return;
  try {
    await ref.read(backupProvider.notifier).restore(uri, autoStart: autoStart);
    if (!context.mounted) return;
    _notice(context, context.tr('容器镜像已还原'));
  } catch (e) {
    if (!context.mounted) return;
    final message = backupErrorText(context, e);
    _notice(context, context.tx('还原失败：$message', 'Restore failed: $message'));
  }
}

class BackupCard extends ConsumerWidget {
  const BackupCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(backupProvider);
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
          if (busy) ...[
            const SizedBox(height: 10),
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
