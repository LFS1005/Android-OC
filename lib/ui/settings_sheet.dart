import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../feel/feel.dart';
import '../l10n/app_strings.dart';
import '../state/appearance_state.dart';
import '../state/server_state.dart';
import '../theme/app_theme.dart';
import 'backup_ui.dart';
import 'debug_page.dart';
import 'liquid_glass.dart';
import 'permission_guide_page.dart';
import 'providers_page.dart';

class SettingsSheet extends ConsumerWidget {
  const SettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final server = ref.watch(serverProvider);
    final appearance = ref.watch(appearanceProvider);
    final isLocal = server.mode == ServerMode.local;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.86),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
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
              const SizedBox(height: 18),
              Text(context.tr('设置'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              LiquidGlass(
                borderRadius: 24,
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    _row(context.tr('连接方式'), isLocal ? context.tr('本机 Ubuntu 容器') : context.tr('远程服务')),
                    const SizedBox(height: 8),
                    _row(context.tr('服务地址'), server.remoteUrl.isEmpty ? 'http://127.0.0.1:4097' : server.remoteUrl),
                    const SizedBox(height: 8),
                    _row(context.tr('OpenCode 版本'), server.version ?? '-'),
                    if (isLocal) ...[
                      const SizedBox(height: 8),
                      _row(context.tr('容器状态'), '${server.phase}${server.message.isEmpty ? '' : ' · ${server.message}'}'),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const _LanguageCard(),
              const SizedBox(height: 14),
              const BackupCard(),
              const SizedBox(height: 14),
              _AppearanceCard(appearance: appearance),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Feel.tap();
                    final rootNav = Navigator.of(context, rootNavigator: true);
                    Navigator.pop(context);
                    rootNav.push(
                      MaterialPageRoute<void>(
                        builder: (pageContext) => PermissionGuidePage(
                          onDone: () => Navigator.of(pageContext).pop(),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.shield_moon_rounded, size: 19),
                  label: Text(context.tr('后台运行权限（防冻结 / 保持连接）')),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Feel.tap();
                    Navigator.pop(context);
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProvidersPage()));
                  },
                  icon: const Icon(Icons.hub_outlined, size: 19),
                  label: Text(context.tr('模型管理（自定义供应商 / 模型配置）')),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Feel.tap();
                    Navigator.pop(context);
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DebugPage()));
                  },
                  icon: const Icon(Icons.bug_report_outlined, size: 19),
                  label: Text(context.tr('调试日志与运行状态')),
                ),
              ),
              const SizedBox(height: 10),
              if (isLocal) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      Feel.thud();
                      await ref.read(serverProvider.notifier).stopLocal();
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.stop_circle_outlined, size: 19),
                    label: Text(context.tr('停止本机容器')),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    Feel.tap();
                    await ref.read(serverProvider.notifier).disconnect();
                    if (context.mounted) Navigator.pop(context);
                  },
                  icon: const Icon(Icons.logout_rounded, size: 19),
                  label: Text(context.tr('断开并切换服务器')),
                ),
              ),
              const SizedBox(height: 16),
              const Center(
                child: Text('And OC 0.1.5 · lean OpenCode client',
                    style: TextStyle(color: OcColors.muted, fontSize: 11.5)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 104, child: Text(label, style: const TextStyle(color: OcColors.muted, fontSize: 12.5))),
          Expanded(
            child: Text(value,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
        ],
      );
}

class _LanguageCard extends ConsumerWidget {
  const _LanguageCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appLanguageProvider);
    String label(AppLanguage language) => switch (language) {
          AppLanguage.system => context.tr('跟随系统'),
          AppLanguage.zh => '中文',
          AppLanguage.en => 'English',
        };
    return LiquidGlass(
      borderRadius: 24,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.translate_rounded, size: 18, color: OcColors.accent),
              const SizedBox(width: 8),
              Text(context.tr('语言'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final language in AppLanguage.values)
                ChoiceChip(
                  label: Text(label(language)),
                  selected: current == language,
                  onSelected: (_) {
                    Feel.tick();
                    ref.read(appLanguageProvider.notifier).set(language);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AppearanceCard extends ConsumerWidget {
  const _AppearanceCard({required this.appearance});

  final AppearanceState appearance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appearanceProvider.notifier);
    return LiquidGlass(
      borderRadius: 24,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.palette_outlined, size: 18, color: OcColors.accent),
              const SizedBox(width: 8),
              Text(context.tr('外观与触感'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          _feelRow(
            context.tr('自动展开当前 thinking'),
            context.tr('流式生成时默认展开当前 thinking，可随时点击收起'),
            appearance.autoExpandThinking,
            (v) {
              Feel.toggle(v);
              controller.setAutoExpandThinking(v);
            },
          ),
          const SizedBox(height: 8),
          Text(context.tr('主题色'), style: const TextStyle(fontSize: 12, color: OcColors.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 9,
            runSpacing: 9,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final color in accentPresets)
                _ColorDot(
                  color: color,
                  selected: appearance.accent.toARGB32() == color.toARGB32(),
                  onTap: () {
                    Feel.tick();
                    controller.setAccent(color);
                  },
                ),
              _ColorDot(
                color: appearance.accent,
                selected: !accentPresets.any((c) => c.toARGB32() == appearance.accent.toARGB32()),
                custom: true,
                onTap: () async {
                  Feel.tap();
                  final picked = await showGlassSheet<Color>(
                    context,
                    isScrollControlled: false,
                    child: _AccentPicker(initial: appearance.accent),
                  );
                  if (picked != null) {
                    Feel.tick();
                    await controller.setAccent(picked);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(context.tr('背景图'), style: const TextStyle(fontSize: 12, color: OcColors.muted)),
          const SizedBox(height: 8),
          if (appearance.backgroundBytes != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.memory(appearance.backgroundBytes!, height: 104, width: double.infinity, fit: BoxFit.cover),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: () async {
                    Feel.tap();
                    final ok = await controller.pickBackground();
                    if (ok) Feel.finished(once: 'background');
                  },
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: Text(appearance.backgroundBytes == null ? context.tr('上传背景图') : context.tr('更换背景图'),
                      style: const TextStyle(fontSize: 12.5)),
                ),
              ),
              if (appearance.backgroundBytes != null) ...[
                const SizedBox(width: 8),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: OcColors.red),
                  onPressed: () {
                    Feel.tap();
                    controller.clearBackground();
                  },
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(context.tr('清除'), style: const TextStyle(fontSize: 12.5)),
                ),
              ],
            ],
          ),
          if (appearance.backgroundBytes != null) ...[
            const SizedBox(height: 10),
            _feelRow(
              context.tr('模糊图片'),
              context.tr('虚化自定义背景图，保证文字清晰'),
              appearance.backgroundBlur,
              (v) {
                Feel.toggle(v);
                controller.setBackgroundBlur(enabled: v);
              },
            ),
            if (appearance.backgroundBlur)
              Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(context.tr('模糊程度'),
                        style: const TextStyle(fontSize: 12, color: OcColors.muted)),
                  ),
                  Expanded(
                    child: Slider(
                      value: appearance.backgroundBlurSigma.clamp(0, 30).toDouble(),
                      min: 0,
                      max: 30,
                      activeColor: OcColors.accent,
                      onChanged: (v) {
                        Feel.detent();
                        controller.setBackgroundBlur(sigma: v, persist: false);
                      },
                      onChangeEnd: (v) => controller.setBackgroundBlur(sigma: v, persist: true),
                    ),
                  ),
                  SizedBox(
                    width: 38,
                    child: Text(
                      '${appearance.backgroundBlurSigma.round()}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 11, color: OcColors.faint, fontFamily: 'JetBrainsMono'),
                    ),
                  ),
                ],
              ),
          ],
          const SizedBox(height: 14),
          Text(context.tr('液态玻璃'), style: const TextStyle(fontSize: 12, color: OcColors.muted)),
          const SizedBox(height: 4),
          _glassSlider(
            context.tr('透明度'),
            appearance.glassTransparency,
            (v) {
              Feel.detent();
              controller.setGlass(transparency: v);
            },
            (v) => controller.setGlass(transparency: v, persist: true),
          ),
          _glassSlider(
            context.tr('高光亮度'),
            appearance.glassHighlight,
            (v) {
              Feel.detent();
              controller.setGlass(highlight: v);
            },
            (v) => controller.setGlass(highlight: v, persist: true),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1),
          const SizedBox(height: 6),
          ValueListenableBuilder<FeelPrefs>(
            valueListenable: Feel.prefs,
            builder: (context, prefs, _) => Column(
              children: [
                _feelRow(
                  context.tr('触感反馈'),
                  context.tr('点击、长按、切换时的震动'),
                  prefs.haptics,
                  (v) {
                    Feel.set(prefs.copyWith(haptics: v));
                    if (v) Feel.toggle(true);
                  },
                ),
                _feelRow(
                  context.tr('回复输出时轻震'),
                  context.tr('流式文字与工具调用的细腻节拍'),
                  prefs.streamHaptics,
                  (v) {
                    Feel.set(prefs.copyWith(streamHaptics: v));
                    if (v) Feel.tick();
                  },
                ),
                const SizedBox(height: 2),
                _glassSlider(
                  context.tr('振动强度'),
                  prefs.strength,
                  (v) {
                    Feel.previewStrength(v);
                    Feel.detent();
                  },
                  (v) => Feel.set(Feel.prefs.value.copyWith(strength: v)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _glassSlider(
    String label,
    double value,
    ValueChanged<double> onChanged,
    ValueChanged<double> onChangeEnd,
  ) =>
      Row(
        children: [
          SizedBox(width: 64, child: Text(label, style: const TextStyle(fontSize: 12, color: OcColors.muted))),
          Expanded(
            child: Slider(
              value: value.clamp(0.0, 1.0),
              activeColor: OcColors.accent,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
          SizedBox(
            width: 38,
            child: Text('${(value * 100).round()}%',
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 11, color: OcColors.faint, fontFamily: 'JetBrainsMono')),
          ),
        ],
      );

  Widget _feelRow(String title, String subtitle, bool value, ValueChanged<bool> onChanged) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 1),
                  Text(subtitle, style: const TextStyle(fontSize: 10.5, color: OcColors.muted)),
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      );
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, required this.selected, required this.onTap, this.custom = false});

  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final bool custom;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: custom
              ? const SweepGradient(colors: [
                  Color(0xFFFF453A),
                  Color(0xFFFFD60A),
                  Color(0xFF30D158),
                  Color(0xFF64D2FF),
                  Color(0xFF4DA3FF),
                  Color(0xFFBF5AF2),
                  Color(0xFFFF453A),
                ])
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color.lerp(color, Colors.white, 0.28)!, color],
                ),
          border: Border.all(
            color: selected ? Colors.white : Colors.white.withValues(alpha: 0.22),
            width: selected ? 2.2 : 0.9,
          ),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: selected ? 0.55 : 0.22), blurRadius: selected ? 12 : 6),
          ],
        ),
        child: custom
            ? const Icon(Icons.colorize_rounded, size: 15, color: Colors.white)
            : selected
                ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                : null,
      ),
    );
  }
}

class _AccentPicker extends StatefulWidget {
  const _AccentPicker({required this.initial});

  final Color initial;

  @override
  State<_AccentPicker> createState() => _AccentPickerState();
}

class _AccentPickerState extends State<_AccentPicker> {
  late HSVColor _hsv;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color.lerp(color, Colors.white, 0.3)!, color],
                    ),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1.2),
                    boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 16)],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(context.tr('自定义主题色'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                TextButton(
                  onPressed: () {
                    Feel.tick();
                    Navigator.pop(context, color);
                  },
                  child: Text(context.tr('完成'), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _slider(context.tr('色相'), _hsv.hue, 0, 360, (v) {
              setState(() => _hsv = _hsv.withHue(v));
              Feel.detent();
            }),
            _slider(context.tr('饱和度'), _hsv.saturation, 0, 1, (v) {
              setState(() => _hsv = _hsv.withSaturation(v));
              Feel.detent();
            }),
            _slider(context.tr('亮度'), _hsv.value, 0.25, 1, (v) {
              setState(() => _hsv = _hsv.withValue(v));
              Feel.detent();
            }),
          ],
        ),
      ),
    );
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged) => Row(
        children: [
          SizedBox(width: 52, child: Text(label, style: const TextStyle(fontSize: 12, color: OcColors.muted))),
          Expanded(
            child: Slider(
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              activeColor: _hsv.toColor(),
              onChanged: onChanged,
            ),
          ),
        ],
      );
}
