import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../feel/feel.dart';
import '../l10n/app_strings.dart';
import '../runtime/access_bridge.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

class PermissionGuidePage extends StatefulWidget {
  const PermissionGuidePage({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<PermissionGuidePage> createState() => _PermissionGuidePageState();
}

class _PermissionGuidePageState extends State<PermissionGuidePage> {
  static const _doneKey = 'onboarding.permissions_done';
  static const _visitedPrefix = 'access.visited.';
  static const _backgroundKey = 'vendor_background';
  static const _autostartKey = 'autostart';

  final _bridge = AccessBridge();
  AppLifecycleListener? _lifecycle;
  AccessStatus? _status;
  bool _loading = true;
  bool _finishing = false;
  int _notifyTries = 0;
  String? _busy;
  final Set<String> _opened = {};
  final Set<String> _visited = {};

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _load();
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final visited = <String>{};
    for (final key in [_backgroundKey, _autostartKey]) {
      if (prefs.getBool('$_visitedPrefix$key') == true) visited.add(key);
    }
    final status = await _bridge.readStatus();
    if (!mounted) return;
    setState(() {
      _visited
        ..clear()
        ..addAll(visited);
      _status = status;
      _loading = false;
    });
  }

  Future<void> _refresh() async {
    final status = await _bridge.readStatus();
    if (!mounted) return;
    setState(() => _status = status);
  }

  Future<void> _finish({bool skipped = false}) async {
    if (_finishing) return;
    _finishing = true;
    Feel.tap();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_doneKey, true);
      if (skipped) await prefs.setBool('onboarding.permissions_skipped', true);
    } catch (_) {}
    if (mounted) widget.onDone();
  }

  Future<void> _requestNotifications() async {
    if (_busy != null) return;
    Feel.tap();
    final again = _notifyTries > 0;
    setState(() {
      _notifyTries++;
      _busy = 'notifications';
    });
    await _bridge.requestNotifications(again: again);
    await _refresh();
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _requestBattery() async {
    if (_busy != null) return;
    Feel.tap();
    setState(() => _busy = 'battery');
    await _bridge.requestBatteryExempt();
    await _refresh();
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _openManual(String key) async {
    if (_busy != null) return;
    Feel.tap();
    setState(() => _busy = key);
    final dest = await _bridge.openVendorSettings(key == _backgroundKey ? 'background' : 'autostart');
    if (!mounted) return;
    setState(() {
      _busy = null;
      _opened.add(key);
    });
    if (dest == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.tr('无法打开系统设置，请手动在系统设置中允许后台运行'))));
    }
  }

  Future<void> _openDetails() async {
    if (_busy != null) return;
    Feel.tap();
    setState(() => _busy = 'details');
    await _bridge.openAppDetails();
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _confirmManual(String key) async {
    Feel.detent();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_visitedPrefix$key', true);
    if (!mounted) return;
    setState(() {
      _visited.add(key);
      _opened.remove(key);
    });
  }

  String _vendorLabel(String? vendor) => switch (vendor) {
        'vivo' => 'vivo / iQOO',
        'xiaomi' => trg('小米 / Redmi / POCO', 'Xiaomi / Redmi / POCO'),
        'huawei' => trg('华为', 'Huawei'),
        'honor' => trg('荣耀', 'Honor'),
        'oppo' => trg('OPPO / 一加 / realme', 'OPPO / OnePlus / realme'),
        'samsung' => trg('三星', 'Samsung'),
        _ => trg('其他 Android 设备', 'Other Android devices'),
      };

  String _vendorBackgroundTitle(String? vendor) => switch (vendor) {
        'vivo' => trg('允许后台高耗电', 'Allow high power usage in background'),
        'xiaomi' => trg('省电策略设为「无限制」', 'Set battery policy to “Unrestricted”'),
        'huawei' || 'honor' => trg('应用启动管理允许后台活动', 'Allow background activity in App launch management'),
        'oppo' => trg('允许后台行为', 'Allow background activity'),
        'samsung' => trg('电池设为「不受限制」', 'Set battery to “Unrestricted”'),
        _ => trg('允许后台运行', 'Allow background running'),
      };

  String _vendorBackgroundPath(AccessStatus status) {
    final app = status.label;
    return switch (status.vendor) {
      'vivo' => trg(
          '电池 › 后台耗电管理 › $app › 允许后台高耗电',
          'Battery › Background power management › $app › Allow high power usage',
        ),
      'xiaomi' => trg(
          '应用设置 › 应用管理 › $app › 省电策略 › 无限制',
          'App settings › App management › $app › Battery policy › Unrestricted',
        ),
      'huawei' || 'honor' => trg(
          '应用 › 应用启动管理 › $app › 关闭自动管理并允许后台活动',
          'Apps › App launch › $app › Disable auto-management and allow background activity',
        ),
      'oppo' => trg(
          '应用 › 应用管理 › $app › 耗电管理 › 允许后台运行',
          'Apps › App management › $app › Power management › Allow background running',
        ),
      'samsung' => trg(
          '应用程序 › $app › 电池 › 不受限制',
          'Apps › $app › Battery › Unrestricted',
        ),
      _ => trg(
          '应用信息 › $app › 电池 › 允许后台运行',
          'App info › $app › Battery › Allow background running',
        ),
    };
  }

  String _autostartPath(AccessStatus status) {
    final app = status.label;
    return switch (status.vendor) {
      'vivo' => trg(
          '权限管理 › 自启动 › $app › 允许自启动',
          'Permissions › Autostart › $app › Allow autostart',
        ),
      'xiaomi' => trg(
          '应用设置 › 应用管理 › $app › 自启动 › 开启',
          'App settings › App management › $app › Autostart › Enable',
        ),
      _ => trg(
          '应用信息 › $app › 自启动 / 后台启动',
          'App info › $app › Autostart / background launch',
        ),
    };
  }

  List<_StepSpec> _steps(AccessStatus status) {
    final vendor = status.vendor;
    final hasVendorBackground = const {'xiaomi', 'vivo', 'huawei', 'honor', 'oppo', 'samsung'}.contains(vendor);
    final hasAutostart = const {'xiaomi', 'vivo'}.contains(vendor);
    return [
      _StepSpec(
        key: 'notifications',
        icon: Icons.notifications_active_rounded,
        title: trg('允许发送通知', 'Allow notifications'),
        subtitle: trg('前台服务保活通知，避免服务被系统悄悄冻结', 'Foreground service notification keeps the service from being frozen silently by the system'),
        path: trg('系统设置 › 通知 › ${status.label} › 允许通知', 'System settings › Notifications › ${status.label} › Allow notifications'),
        done: status.notifications,
        busy: _busy == 'notifications',
        actionLabel: trg('去开启', 'Turn on'),
        onAction: _requestNotifications,
      ),
      _StepSpec(
        key: 'battery',
        icon: Icons.battery_charging_full_rounded,
        title: trg('忽略电池优化', 'Ignore battery optimization'),
        subtitle: trg('息屏或切到后台时，系统不限制容器进程', 'Keeps the container process unrestricted when the screen is off or the app is in the background'),
        path: trg('系统设置 › 电池 › 电池优化 › ${status.label} › 不优化', 'System settings › Battery › Battery optimization › ${status.label} › Don’t optimize'),
        done: status.batteryExempt,
        busy: _busy == 'battery',
        actionLabel: trg('去开启', 'Turn on'),
        onAction: _requestBattery,
      ),
      if (hasVendorBackground)
        _StepSpec(
          key: _backgroundKey,
          icon: Icons.memory_rounded,
          title: _vendorBackgroundTitle(vendor),
          subtitle: trg('${_vendorLabel(vendor)} 额外的后台省电限制', '${_vendorLabel(vendor)} extra background power restrictions'),
          path: _vendorBackgroundPath(status),
          done: _visited.contains(_backgroundKey),
          manual: true,
          opened: _opened.contains(_backgroundKey),
          busy: _busy == _backgroundKey,
          onAction: () => _openManual(_backgroundKey),
          onConfirm: () => _confirmManual(_backgroundKey),
        ),
      if (hasAutostart)
        _StepSpec(
          key: _autostartKey,
          icon: Icons.restart_alt_rounded,
          title: trg('允许自启动', 'Allow autostart'),
          subtitle: trg('重启手机或服务被回收后，能自动拉起后台服务', 'Automatically restarts the background service after a reboot or when it is reclaimed'),
          path: _autostartPath(status),
          done: _visited.contains(_autostartKey),
          manual: true,
          opened: _opened.contains(_autostartKey),
          busy: _busy == _autostartKey,
          onAction: () => _openManual(_autostartKey),
          onConfirm: () => _confirmManual(_autostartKey),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final steps = status == null ? const <_StepSpec>[] : _steps(status);
    final allDone = status != null && steps.isNotEmpty && steps.every((s) => s.done);
    final doneCount = steps.where((s) => s.done).length;
    return Scaffold(
      body: OcBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 10, 0),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: OcColors.accent.withValues(alpha: 0.18),
                        border: Border.all(color: OcColors.accent.withValues(alpha: 0.35)),
                      ),
                      child: Icon(Icons.shield_moon_rounded, color: OcColors.accent, size: 21),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(context.tr('后台运行权限'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 0.2)),
                    ),
                    TextButton(
                      onPressed: () => _finish(skipped: true),
                      child: Text(context.tr('跳过'), style: const TextStyle(color: OcColors.muted)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  children: [
                    Text(context.tr('让本机服务一直在后台跑'),
                        style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800, height: 1.2)),
                    const SizedBox(height: 8),
                    Text(
                      context.tr('本机 Ubuntu 和 OpenCode 要在后台持续运行。Android 会冻结后台应用，通知、电池优化和厂商省电策略都可能让服务断掉。照着下面逐项开启即可，所有 Android 品牌通用。'),
                      style: const TextStyle(fontSize: 13, height: 1.55, color: OcColors.muted),
                    ),
                    if (status != null) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _InfoPill(icon: Icons.android_rounded, text: _vendorLabel(status.vendor)),
                          _InfoPill(icon: Icons.phone_android_rounded, text: status.label),
                          _InfoPill(
                            icon: Icons.check_circle_rounded,
                            text: steps.isEmpty ? context.tr('正在检测') : context.tx('$doneCount / ${steps.length} 已开启', '$doneCount / ${steps.length} enabled'),
                            active: allDone,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    else if (status == null)
                      _GlassNote(
                        icon: Icons.info_outline_rounded,
                        text: context.tr('当前环境无法读取系统权限状态，请手动在系统设置中允许本应用后台运行、关闭电池优化并开启自启动。'),
                        actionLabel: context.tr('打开应用详情'),
                        onAction: _openDetails,
                      )
                    else ...[
                      for (final step in steps) ...[
                        _StepCard(step: step),
                        const SizedBox(height: 12),
                      ],
                      _GlassNote(
                        icon: Icons.layers_outlined,
                        text: context.tr('已经开完还没生效？点这里打开应用详情再确认一次；本页随时可从「设置 › 后台运行权限」重新进入。'),
                        actionLabel: context.tr('打开应用详情'),
                        onAction: _openDetails,
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      backgroundColor: allDone ? OcColors.accent : OcColors.surfaceHigh,
                      foregroundColor: allDone ? OcColors.onAccent : OcColors.muted,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: allDone ? () => _finish() : null,
                    icon: Icon(allDone ? Icons.check_rounded : Icons.lock_clock_rounded, size: 20),
                    label: Text(allDone ? context.tr('完成，继续') : context.tr('开启上面各项后继续'),
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepSpec {
  const _StepSpec({
    required this.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.path,
    required this.done,
    required this.busy,
    this.manual = false,
    this.opened = false,
    this.actionLabel,
    this.onAction,
    this.onConfirm,
  });

  final String key;
  final IconData icon;
  final String title;
  final String subtitle;
  final String path;
  final bool done;
  final bool busy;
  final bool manual;
  final bool opened;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onConfirm;
}

class _StepCard extends StatelessWidget {
  const _StepCard({required this.step});

  final _StepSpec step;

  @override
  Widget build(BuildContext context) {
    final tone = step.done ? OcColors.green : OcColors.accent;
    return LiquidGlass(
      borderRadius: 24,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: tone.withValues(alpha: 0.16),
                  border: Border.all(color: tone.withValues(alpha: 0.28)),
                ),
                child: Icon(step.done ? Icons.check_rounded : step.icon, color: tone, size: 20),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(step.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(step.subtitle, style: const TextStyle(fontSize: 11.5, height: 1.4, color: OcColors.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StatusChip(done: step.done, manual: step.manual && !step.done),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: OcColors.hairline),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.route_rounded, size: 14, color: OcColors.faint),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(step.path,
                      style: const TextStyle(fontSize: 11.5, height: 1.45, color: OcColors.muted)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: _buildAction(),
          ),
        ],
      ),
    );
  }

  Widget _buildAction() {
    if (step.done) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          foregroundColor: OcColors.green,
          side: BorderSide(color: OcColors.green.withValues(alpha: 0.32)),
        ),
        onPressed: null,
        icon: const Icon(Icons.check_rounded, size: 18),
        label: Text(step.manual ? trg('已确认开启', 'Confirmed enabled') : trg('已开启', 'Enabled'),
            style: const TextStyle(fontWeight: FontWeight.w600)),
      );
    }
    if (step.manual && step.opened) {
      return Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: step.busy ? null : step.onConfirm,
              icon: const Icon(Icons.task_alt_rounded, size: 18),
              label: Text(trg('我已开启', "I've enabled it"), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: step.busy ? null : step.onAction,
            child: Text(trg('再去一次', 'Open again')),
          ),
        ],
      );
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
      onPressed: step.busy ? null : step.onAction,
      icon: step.busy
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(step.manual ? Icons.open_in_new_rounded : Icons.arrow_forward_rounded, size: 18),
      label: Text(step.manual ? trg('去设置', 'Open settings') : (step.actionLabel ?? trg('去开启', 'Turn on')),
          style: const TextStyle(fontWeight: FontWeight.w700)),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.done, required this.manual});

  final bool done;
  final bool manual;

  @override
  Widget build(BuildContext context) {
    final color = done ? OcColors.green : (manual ? OcColors.amber : OcColors.faint);
    final text = done ? context.tr('已开启') : (manual ? context.tr('待确认') : context.tr('未开启'));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.text, this.active = false});

  final IconData icon;
  final String text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? OcColors.green : OcColors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: OcColors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: active ? OcColors.green : OcColors.accent),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _GlassNote extends StatelessWidget {
  const _GlassNote({required this.icon, required this.text, required this.actionLabel, required this.onAction});

  final IconData icon;
  final String text;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: 20,
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(icon, size: 16, color: OcColors.faint),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(text, style: const TextStyle(fontSize: 11.5, height: 1.5, color: OcColors.muted)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: onAction,
              icon: const Icon(Icons.open_in_new_rounded, size: 15),
              label: Text(actionLabel, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }
}
