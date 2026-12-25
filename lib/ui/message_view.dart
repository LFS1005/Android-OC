import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../feel/feel.dart';
import '../l10n/app_strings.dart';
import '../state/appearance_state.dart';
import '../theme/app_theme.dart';
import 'dsh_ui_view.dart';
import 'image_viewer.dart';
import 'liquid_glass.dart';

class MessageView extends StatefulWidget {
  const MessageView({
    super.key,
    required this.message,
    this.onFork,
    this.onRevert,
    this.onRegenerate,
    this.isLastAssistant = false,
    this.forking = false,
  });

  final OcMessage message;
  final VoidCallback? onFork;
  final VoidCallback? onRevert;
  final VoidCallback? onRegenerate;
  final bool isLastAssistant;
  final bool forking;

  @override
  State<MessageView> createState() => _MessageViewState();
}

class _MessageViewState extends State<MessageView> {
  bool _showActions = false;

  void _toggle() => setState(() => _showActions = !_showActions);

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: widget.message.plainText));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('已复制')), duration: const Duration(milliseconds: 1200)),
    );
  }

  void _openSelection(BuildContext context) {
    final text = widget.message.plainText;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 36),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.text_fields_rounded, size: 18, color: OcColors.accent),
                    SizedBox(width: 8),
                    Text(context.tr('选择文本'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      text,
                      style: const TextStyle(color: OcColors.text, fontSize: 14.5, height: 1.6),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(context.tr('已复制')), duration: const Duration(milliseconds: 1200)),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(context.tr('复制全文')),
                    ),
                    const SizedBox(width: 4),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: Text(context.tr('关闭')),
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

  void _showAssistantMenu(BuildContext context) {
    final message = widget.message;
    final sheetContext = context;
    Feel.press();
    showGlassSheet<void>(
      context,
      isScrollControlled: false,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 16, color: OcColors.accent),
                    const SizedBox(width: 8),
                    Text(context.tr('AI 消息'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    Text(
                      context.tx('${message.plainText.length} 字', '${message.plainText.length} chars'),
                      style: const TextStyle(fontSize: 11.5, color: OcColors.faint),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.text_fields_rounded, size: 20),
                title: Text(context.tr('选择文本'), style: const TextStyle(fontSize: 14)),
                subtitle: Text(context.tr('长按可选择部分内容'),
                    style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
                onTap: () {
                  Feel.tap();
                  Navigator.pop(sheetContext);
                  _openSelection(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded, size: 20),
                title: Text(context.tr('复制全文'), style: const TextStyle(fontSize: 14)),
                onTap: () {
                  Feel.tap();
                  Navigator.pop(sheetContext);
                  _copy(context);
                },
              ),
              if (widget.onFork != null)
                ListTile(
                  leading: const Icon(Icons.fork_right_rounded, size: 20),
                  title: Text(context.tr('从这里 Fork 会话'), style: const TextStyle(fontSize: 14)),
                  onTap: () {
                    Feel.tap();
                    Navigator.pop(sheetContext);
                    setState(() => _showActions = false);
                    widget.onFork!();
                  },
                ),
              if (widget.onRegenerate != null)
                ListTile(
                  leading: const Icon(Icons.refresh_rounded, size: 20),
                  title: Text(context.tr('重新生成'), style: const TextStyle(fontSize: 14)),
                  onTap: () {
                    Feel.tap();
                    Navigator.pop(sheetContext);
                    setState(() => _showActions = false);
                    widget.onRegenerate!();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    if (message.role == 'user') {
      return _UserMessage(
        message: message,
        showActions: _showActions,
        onTap: _toggle,
        onCopy: () => _copy(context),
        onRevert: widget.onRevert == null
            ? null
            : () {
                setState(() => _showActions = false);
                widget.onRevert!();
              },
      );
    }
    return _AssistantMessage(
      message: message,
      showActions: _showActions,
      onTap: _toggle,
      onLongPress: () => _showAssistantMenu(context),
      onCopy: () => _copy(context),
      onFork: widget.onFork == null
          ? null
          : () {
              setState(() => _showActions = false);
              widget.onFork!();
            },
      onRegenerate: widget.onRegenerate == null
          ? null
          : () {
              setState(() => _showActions = false);
              widget.onRegenerate!();
            },
      forking: widget.forking,
    );
  }
}

class _QuietAction extends StatelessWidget {
  const _QuietAction({required this.icon, required this.tooltip, this.onTap, this.busy = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: busy ? null : onTap,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: 36,
          child: Center(
            child: busy
                ? const SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(strokeWidth: 1.8, color: OcColors.faint),
                  )
                : Icon(icon, size: 19, color: OcColors.faint),
          ),
        ),
      ),
    );
  }
}

class _UserMessage extends StatefulWidget {
  const _UserMessage({
    required this.message,
    required this.showActions,
    required this.onTap,
    required this.onCopy,
    this.onRevert,
  });

  final OcMessage message;
  final bool showActions;
  final VoidCallback onTap;
  final VoidCallback onCopy;
  final VoidCallback? onRevert;

  @override
  State<_UserMessage> createState() => _UserMessageState();
}

class _UserMessageState extends State<_UserMessage> {
  final Map<String, Uint8List> _decodedImages = {};
  OcMessage? _builtMessage;
  bool? _builtShowActions;
  bool? _builtHasRevert;
  String? _builtStamp;
  Widget? _builtWidget;

  OcMessage get message => widget.message;
  bool get showActions => widget.showActions;
  VoidCallback get onTap => widget.onTap;
  VoidCallback get onCopy => widget.onCopy;
  VoidCallback? get onRevert => widget.onRevert;

  Uint8List? _decodeImage(String url) {
    final cached = _decodedImages[url];
    if (cached != null) return cached;
    try {
      final decoded = base64Decode(url.substring(url.indexOf(',') + 1));
      _decodedImages[url] = decoded;
      return decoded;
    } catch (_) {
      return null;
    }
  }

  void _showImageMenu(BuildContext context) {
    final sheetContext = context;
    Feel.press();
    showGlassSheet<void>(
      context,
      isScrollControlled: false,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.undo_rounded, size: 20),
                title: Text(context.tr('撤回并填入输入框'), style: const TextStyle(fontSize: 14)),
                subtitle: Text(context.tr('撤回这条消息及其后的内容'),
                    style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
                onTap: () {
                  Feel.tap();
                  Navigator.pop(sheetContext);
                  onRevert?.call();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final language = AppLocaleScope.of(context);
    final stamp = '$language|${OcColors.accent.toARGB32()}|${OcGlass.transparency}|${OcGlass.highlight}';
    final hasRevert = widget.onRevert != null;
    if (_builtWidget == null ||
        !identical(_builtMessage, widget.message) ||
        _builtShowActions != widget.showActions ||
        _builtHasRevert != hasRevert ||
        _builtStamp != stamp) {
      _builtMessage = widget.message;
      _builtShowActions = widget.showActions;
      _builtHasRevert = hasRevert;
      _builtStamp = stamp;
      _builtWidget = _buildMessage(context);
    }
    return _builtWidget!;
  }

  Widget _buildMessage(BuildContext context) {
    final text = message.plainText;
    final images = <Widget>[];
    for (final part in message.parts) {
      if (part['type'] != 'file') continue;
      final mime = part['mime']?.toString() ?? '';
      final url = part['url']?.toString() ?? '';
      final filename = part['filename']?.toString() ?? part['name']?.toString() ?? '';
      if (!mime.startsWith('image/') && !url.startsWith('data:image/')) continue;
      Uint8List? bytes;
      String? remoteUrl;
      Widget? child;
      if (url.startsWith('data:')) {
        bytes = _decodeImage(url);
        if (bytes != null) {
          child = Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
        }
      } else if (url.startsWith('http')) {
        remoteUrl = url;
        child = Image.network(url, fit: BoxFit.cover);
      }
      if (child != null) {
        images.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => showOcImageViewer(
              context,
              bytes: bytes,
              url: remoteUrl,
              label: filename.isEmpty ? null : filename,
            ),
            onLongPress: onRevert == null ? null : () => _showImageMenu(context),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(width: 150, height: 150, child: child),
            ),
          ),
        );
      }
    }
    if (text.isEmpty && images.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (images.isNotEmpty) ...[
            Wrap(alignment: WrapAlignment.end, spacing: 6, runSpacing: 6, children: images),
            const SizedBox(height: 6),
          ],
          if (text.isNotEmpty)
            GestureDetector(
              onTap: () => widget.onTap(),
              onLongPress: () => widget.onTap(),
              behavior: HitTestBehavior.translucent,
              child: Align(
                alignment: Alignment.centerRight,
                child: LiquidGlass(
                  margin: const EdgeInsets.only(left: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  borderRadius: 22,
                  blur: 0,
                  tint: OcColors.accent,
                  sheen: 0.08,
                  child: SelectableText(
                    text,
                    onTap: () => widget.onTap(),
                    style: const TextStyle(color: OcColors.text, fontSize: 15, height: 1.5),
                  ),
                ),
              ),
            ),
          AnimatedSize(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            alignment: Alignment.centerRight,
            child: showActions
                ? Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _QuietAction(icon: Icons.copy_rounded, tooltip: context.tr('复制'), onTap: () => widget.onCopy()),
                        if (widget.onRevert != null)
                          _QuietAction(
                              icon: Icons.undo_rounded,
                              tooltip: context.tr('撤回并填入输入框'),
                              onTap: () => widget.onRevert?.call()),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _AssistantMessage extends StatefulWidget {
  const _AssistantMessage({
    required this.message,
    required this.showActions,
    required this.onTap,
    required this.onLongPress,
    required this.onCopy,
    this.onFork,
    this.onRegenerate,
    this.forking = false,
  });

  final OcMessage message;
  final bool showActions;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onCopy;
  final VoidCallback? onFork;
  final VoidCallback? onRegenerate;
  final bool forking;

  @override
  State<_AssistantMessage> createState() => _AssistantMessageState();
}

class _AssistantMessageState extends State<_AssistantMessage> {
  final Map<String, _CachedAssistantPart> _partCache = {};
  String _cacheStamp = '';

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final parts = message.parts;
    final stamp = '$currentLanguageCode|${OcColors.accent.toARGB32()}|${OcGlass.transparency}|${OcGlass.highlight}';
    if (stamp != _cacheStamp) {
      _cacheStamp = stamp;
      _partCache.clear();
    }
    final streaming = message.info['time']?['completed'] == null && message.info['error'] == null;
    final children = <Widget>[];
    var lastWasProcess = false;
    for (final part in parts) {
      final type = part['type']?.toString() ?? '';
      final cacheKey = '${message.id}:${part['id'] ?? type}';
      final key = ValueKey(cacheKey);
      switch (type) {
        case 'reasoning':
          final text = (part['text'] ?? part['reasoning'] ?? '').toString();
          if (text.trim().isEmpty) continue;
          final active = part['time']?['end'] == null && streaming;
          final cached = _partCache[cacheKey];
          final Widget partWidget;
          if (cached != null &&
              identical(cached.part, part) &&
              cached.streaming == streaming &&
              cached.active == active &&
              cached.running == false) {
            partWidget = cached.widget;
          } else {
            partWidget = _ThinkingPill(key: key, text: text, active: active);
            _partCache[cacheKey] = _CachedAssistantPart(
              part: part,
              streaming: streaming,
              active: active,
              running: false,
              widget: partWidget,
            );
          }
          children.add(partWidget);
          lastWasProcess = true;
        case 'tool':
          final cached = _partCache[cacheKey];
          final Widget partWidget;
          if (cached != null &&
              identical(cached.part, part) &&
              cached.streaming == streaming &&
              cached.active == false) {
            partWidget = cached.widget;
          } else {
            final info = _ToolInfo.fromPart(part);
            if (info == null) continue;
            final running = info.status == 'running' || info.status == 'pending';
            partWidget = _ToolRow(key: key, info: info, running: running);
            _partCache[cacheKey] = _CachedAssistantPart(
              part: part,
              streaming: streaming,
              active: false,
              running: running,
              widget: partWidget,
            );
          }
          children.add(partWidget);
          lastWasProcess = true;
        case 'text':
          final text = part['text']?.toString() ?? '';
          if (text.trim().isEmpty) continue;
          if (lastWasProcess) children.add(const SizedBox(height: 8));
          final cached = _partCache[cacheKey];
          final Widget partWidget;
          if (cached != null &&
              identical(cached.part, part) &&
              cached.streaming == streaming &&
              cached.active == false &&
              cached.running == false) {
            partWidget = cached.widget;
          } else {
            partWidget = Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: RichMarkdown(
                text,
                streaming: streaming,
                style: const TextStyle(color: OcColors.text, fontSize: 15, height: 1.62),
              ),
            );
            _partCache[cacheKey] = _CachedAssistantPart(
              part: part,
              streaming: streaming,
              active: false,
              running: false,
              widget: partWidget,
            );
          }
          children.add(partWidget);
          lastWasProcess = false;
        case 'file':
          final cached = _partCache[cacheKey];
          final Widget partWidget;
          if (cached != null &&
              identical(cached.part, part) &&
              cached.streaming == streaming &&
              cached.active == false &&
              cached.running == false) {
            partWidget = cached.widget;
          } else {
            partWidget = _FileRow(
              key: key,
              name: part['filename']?.toString() ?? part['name']?.toString() ?? context.tr('文件'),
              detail: part['url']?.toString() ?? part['mime']?.toString() ?? '',
            );
            _partCache[cacheKey] = _CachedAssistantPart(
              part: part,
              streaming: streaming,
              active: false,
              running: false,
              widget: partWidget,
            );
          }
          children.add(partWidget);
          lastWasProcess = true;
        case 'patch':
          final cached = _partCache[cacheKey];
          final Widget partWidget;
          if (cached != null &&
              identical(cached.part, part) &&
              cached.streaming == streaming &&
              cached.active == false &&
              cached.running == false) {
            partWidget = cached.widget;
          } else {
            final files = (part['files'] as List? ?? const []).map((e) => '$e').join(', ');
            partWidget = _FileRow(key: key, name: files.isEmpty ? context.tr('代码修改') : files, detail: 'patch');
            _partCache[cacheKey] = _CachedAssistantPart(
              part: part,
              streaming: streaming,
              active: false,
              running: false,
              widget: partWidget,
            );
          }
          children.add(partWidget);
          lastWasProcess = true;
        default:
          break;
      }
    }
    final error = (message.info['error'] as Map?)?.cast<String, dynamic>();
    if (error != null) {
      final msg = (error['data'] as Map?)?['message'] ?? error['name'] ?? context.tr('模型调用失败');
      children.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(Icons.error_outline_rounded, size: 16, color: OcColors.red),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SelectableText('$msg', style: const TextStyle(color: OcColors.red, fontSize: 13, height: 1.45)),
            ),
          ],
        ),
      ));
    }
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            behavior: HitTestBehavior.translucent,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            alignment: Alignment.centerLeft,
            child: widget.showActions
                ? Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        _QuietAction(icon: Icons.copy_rounded, tooltip: context.tr('复制'), onTap: widget.onCopy),
                        if (widget.onFork != null)
                          _QuietAction(
                            icon: Icons.fork_right_rounded,
                            tooltip: context.tr('从这里 Fork 会话'),
                            onTap: widget.onFork,
                            busy: widget.forking,
                          ),
                        if (widget.onRegenerate != null)
                          _QuietAction(icon: Icons.refresh_rounded, tooltip: context.tr('重新生成'), onTap: widget.onRegenerate),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _CachedAssistantPart {
  const _CachedAssistantPart({
    required this.part,
    required this.streaming,
    required this.active,
    required this.running,
    required this.widget,
  });

  final Map<String, dynamic> part;
  final bool streaming;
  final bool active;
  final bool running;
  final Widget widget;
}

class _ThinkingPill extends ConsumerStatefulWidget {
  const _ThinkingPill({super.key, required this.text, required this.active});

  final String text;
  final bool active;

  @override
  ConsumerState<_ThinkingPill> createState() => _ThinkingPillState();
}

class _ThinkingPillState extends ConsumerState<_ThinkingPill> {
  bool _expanded = false;
  bool _userCollapsed = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _expanded = ref.read(appearanceProvider).autoExpandThinking;
  }

  @override
  void didUpdateWidget(covariant _ThinkingPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      _expanded = ref.read(appearanceProvider).autoExpandThinking;
      _userCollapsed = false;
    } else if (oldWidget.active && !widget.active) {
      _expanded = false;
      _userCollapsed = false;
    }
  }

  void _collapse() {
    if (!_expanded) return;
    setState(() {
      _expanded = false;
      _userCollapsed = true;
    });
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      _userCollapsed = !_expanded;
    });
  }

  static String _preview(String text) {
    final trimmed = text.trimLeft();
    final newline = trimmed.indexOf('\n');
    return (newline < 0 ? trimmed : trimmed.substring(0, newline)).replaceAll('**', '').trim();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(appearanceProvider.select((state) => state.autoExpandThinking), (previous, next) {
      if (previous == next || !widget.active) return;
      setState(() {
        if (next) {
          if (!_userCollapsed) _expanded = true;
        } else {
          _expanded = false;
          _userCollapsed = false;
        }
      });
    });
    final open = _expanded;
    final preview = open ? '' : _preview(widget.text);
    final header = _StreamFrame(
      onTap: _toggle,
      child: Row(
        children: [
          _Lead(
            child: _GlyphBox(color: OcColors.accent, icon: Icons.blur_on_rounded),
          ),
          const SizedBox(width: 8),
          Text(
            widget.active ? context.tr('思考中') : context.tr('思考'),
            style: const TextStyle(color: OcColors.muted, fontSize: 14, height: 1.3),
          ),
          if (preview.isNotEmpty) ...[
            const _StreamDot(),
            Expanded(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => LinearGradient(
                  colors: const [Colors.black, Colors.transparent],
                  stops: [((rect.width - 40) / rect.width).clamp(0.0, 1.0), 1],
                ).createShader(rect),
                child: Text(
                  preview,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(color: OcColors.faint, fontSize: 13, height: 1.3),
                ),
              ),
            ),
          ] else
            const Spacer(),
          const SizedBox(width: 4),
          _Chevron(open: open),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        header,
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: open
              ? Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: _StreamThread(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _collapse,
                      child: RichMarkdown(
                        widget.text.trim(),
                        streaming: widget.active,
                        style: const TextStyle(color: OcColors.faint, fontSize: 13.5, height: 1.55),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _ToolRow extends StatefulWidget {
  const _ToolRow({super.key, required this.info, required this.running});

  final _ToolInfo info;
  final bool running;

  @override
  State<_ToolRow> createState() => _ToolRowState();
}

class _ToolRowState extends State<_ToolRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final failed = info.status == 'error';
    final header = _StreamFrame(
      onTap: () => setState(() => _expanded = !_expanded),
      child: Row(
        children: [
          _Lead(child: _GlyphBox(color: info.color, icon: info.icon)),
          const SizedBox(width: 8),
          Text(info.verb, style: const TextStyle(color: OcColors.muted, fontSize: 14, height: 1.3)),
          if (info.summary.isNotEmpty) ...[
            const _StreamDot(),
            Expanded(
              child: Text(
                info.summary,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: failed ? OcColors.red : OcColors.faint,
                  fontSize: 13,
                  height: 1.3,
                  fontFamily: info.code ? 'JetBrainsMono' : null,
                ),
              ),
            ),
          ] else
            const Spacer(),
          const SizedBox(width: 8),
          if (widget.running)
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 1.6, color: OcColors.faint),
            )
          else if (failed)
            const Icon(Icons.close_rounded, size: 15, color: OcColors.red)
          else if (info.added > 0 || info.removed > 0)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (info.added > 0)
                  Text('+${info.added}', style: const TextStyle(color: OcColors.green, fontSize: 12)),
                if (info.added > 0 && info.removed > 0) const SizedBox(width: 4),
                if (info.removed > 0)
                  Text('−${info.removed}', style: const TextStyle(color: OcColors.red, fontSize: 12)),
              ],
            ),
          const SizedBox(width: 4),
          _Chevron(open: _expanded),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        header,
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: _StreamThread(child: _ToolDetail(info: info)),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _ToolDetail extends StatelessWidget {
  const _ToolDetail({required this.info});

  final _ToolInfo info;

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[];
    if (info.inputText.isNotEmpty) {
      blocks.add(_CodeWell(label: context.tr('输入'), text: info.inputText));
    }
    if (info.outputText.isNotEmpty) {
      if (blocks.isNotEmpty) blocks.add(const SizedBox(height: 8));
      blocks.add(_CodeWell(label: info.status == 'error' ? context.tr('错误') : context.tr('输出'), text: info.outputText, danger: info.status == 'error'));
    }
    if (blocks.isEmpty) {
      blocks.add(Text(context.tr('无详细内容'), style: const TextStyle(color: OcColors.faint, fontSize: 12.5)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: blocks);
  }
}

class _CodeWell extends StatelessWidget {
  const _CodeWell({required this.label, required this.text, this.danger = false});

  final String label;
  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: danger ? OcColors.red : OcColors.faint, fontSize: 11.5)),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 260),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: OcColors.code,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: OcColors.hairline, width: 0.8),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: TextStyle(
                fontFamily: 'JetBrainsMono',
                fontSize: 11.5,
                height: 1.5,
                color: danger ? OcColors.red : OcColors.muted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({super.key, required this.name, required this.detail});

  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return _StreamFrame(
      child: Row(
        children: [
          const _Lead(child: _GlyphBox(color: OcColors.info, icon: Icons.attach_file_rounded)),
          const SizedBox(width: 8),
          Text(context.tr('文件'), style: const TextStyle(color: OcColors.muted, fontSize: 14, height: 1.3)),
          const _StreamDot(),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: OcColors.faint, fontSize: 13, height: 1.3),
            ),
          ),
          if (detail.isNotEmpty) Text(detail, style: const TextStyle(color: OcColors.faint, fontSize: 11.5)),
        ],
      ),
    );
  }
}

class _StreamFrame extends StatelessWidget {
  const _StreamFrame({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: child,
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: content,
    );
  }
}

class _Lead extends StatelessWidget {
  const _Lead({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: 24, child: Center(child: child));
}

class _GlyphBox extends StatelessWidget {
  const _GlyphBox({required this.color, required this.icon});

  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.17),
        borderRadius: BorderRadius.circular(7.5),
      ),
      child: Icon(icon, size: 14, color: color),
    );
  }
}

class _StreamDot extends StatelessWidget {
  const _StreamDot();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Container(width: 3, height: 3, decoration: const BoxDecoration(color: OcColors.faint, shape: BoxShape.circle)),
      );
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
        turns: open ? 0.5 : 0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: OcColors.faint),
      );
}

class _StreamThread extends StatelessWidget {
  const _StreamThread({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RailPainter(OcColors.rule.withValues(alpha: 0.8)),
      child: Padding(
        padding: const EdgeInsets.only(left: 32),
        child: child,
      ),
    );
  }
}

class _RailPainter extends CustomPainter {
  _RailPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height <= 8) return;
    canvas.drawLine(
      const Offset(12, 4),
      Offset(12, size.height - 4),
      Paint()
        ..color = color
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RailPainter oldDelegate) => oldDelegate.color != color;
}

class _ToolInfo {
  const _ToolInfo({
    required this.verb,
    required this.summary,
    required this.code,
    required this.icon,
    required this.color,
    required this.status,
    required this.inputText,
    required this.outputText,
    this.added = 0,
    this.removed = 0,
  });

  final String verb;
  final String summary;
  final bool code;
  final IconData icon;
  final Color color;
  final String status;
  final String inputText;
  final String outputText;
  final int added;
  final int removed;

  static _ToolInfo? fromPart(Map<String, dynamic> part) {
    final name = part['tool']?.toString() ?? '';
    if (name.isEmpty) return null;
    final state = (part['state'] as Map?)?.cast<String, dynamic>() ?? const {};
    final input = state['input'];
    final inputMap = input is Map ? input.cast<String, dynamic>() : const <String, dynamic>{};
    final status = state['status']?.toString() ?? 'pending';
    final output = (state['output'] ?? state['error'] ?? '').toString();
    final title = state['title']?.toString() ?? '';
    final lower = name.toLowerCase();
    var verb = trg('工具', 'tool');
    var summary = title;
    var code = false;
    var icon = Icons.build_outlined;
    var color = OcColors.muted;
    var added = 0;
    var removed = 0;

    String pathOf() {
      final p = (inputMap['filePath'] ?? inputMap['path'] ?? inputMap['file_path'] ?? '').toString();
      if (p.isEmpty) return title;
      return p;
    }

    if (lower == 'bash' || lower == 'shell') {
      verb = trg('运行', 'run');
      summary = (inputMap['command'] ?? title).toString();
      code = true;
      icon = Icons.terminal_rounded;
      color = OcColors.info;
    } else if (lower == 'read' || lower == 'read_image') {
      verb = trg('读取', 'read');
      summary = pathOf();
      icon = Icons.description_outlined;
      color = OcColors.info;
    } else if (lower == 'write' || lower == 'edit') {
      verb = trg('编辑', 'edit');
      summary = pathOf();
      icon = Icons.edit_outlined;
      color = OcColors.amber;
      final oldText = (inputMap['oldString'] ?? inputMap['old_string'] ?? '').toString();
      final newText = (inputMap['newString'] ?? inputMap['new_string'] ?? '').toString();
      final content = (inputMap['content'] ?? '').toString();
      final meta = state['metadata'];
      final diff = meta is Map ? (meta['diff']?.toString() ?? '') : '';
      if (diff.isNotEmpty) {
        for (final line in diff.split('\n')) {
          if (line.startsWith('+') && !line.startsWith('+++')) added++;
          if (line.startsWith('-') && !line.startsWith('---')) removed++;
        }
      } else if (content.isNotEmpty) {
        added = content.split('\n').length;
      } else {
        final counts = _lineDelta(oldText, newText);
        added = counts.$1;
        removed = counts.$2;
      }
    } else if (lower.contains('grep') || lower.contains('glob') || lower == 'search') {
      verb = trg('搜索', 'search');
      final pattern = (inputMap['pattern'] ?? inputMap['query'] ?? '').toString();
      final path = (inputMap['path'] ?? '').toString();
      summary = pattern.isEmpty ? title : (path.isEmpty ? pattern : '$pattern · $path');
      icon = Icons.search_rounded;
      color = const Color(0xFFBEAEDE);
    } else if (lower.contains('webfetch') || lower.contains('websearch') || lower.contains('web_fetch') || lower.contains('web_search')) {
      verb = lower.contains('search') ? trg('搜索', 'search') : trg('浏览', 'browse');
      summary = (inputMap['url'] ?? inputMap['query'] ?? title).toString();
      icon = Icons.public_rounded;
      color = OcColors.green;
    } else if (lower.contains('todowrite') || lower.contains('todo')) {
      verb = trg('待办', 'todo');
      final todos = inputMap['todos'];
      summary = todos is List ? trg('${todos.length} 项', '${todos.length} items') : title;
      icon = Icons.checklist_rounded;
      color = OcColors.green;
    } else if (lower.contains('task') || lower.contains('agent') || lower.contains('subagent')) {
      verb = trg('代理', 'agent');
      summary = (inputMap['description'] ?? inputMap['subagent_type'] ?? title).toString();
      icon = Icons.smart_toy_outlined;
      color = OcColors.accent;
    } else if (lower.contains('patch')) {
      verb = trg('编辑', 'edit');
      final files = (inputMap['filePath'] ?? inputMap['files'] ?? title);
      summary = files is List ? files.join(', ') : files.toString();
      icon = Icons.edit_outlined;
      color = OcColors.amber;
    } else if (lower.contains('question')) {
      verb = trg('提问', 'ask');
      summary = title;
      icon = Icons.help_outline_rounded;
      color = OcColors.accent;
    } else {
      verb = name;
      summary = title.isNotEmpty ? title : (inputMap['description']?.toString() ?? '');
      icon = Icons.build_outlined;
      color = OcColors.muted;
    }

    var inputText = '';
    if (input is Map && input.isNotEmpty) {
      try {
        inputText = const JsonEncoder.withIndent('  ').convert(input);
      } catch (_) {
        inputText = '$input';
      }
    } else if (input != null) {
      inputText = '$input';
    }
    if (inputText.length > 6000) inputText = '${inputText.substring(0, 6000)}\n… ${trg('(已截断)', '(truncated)')}';
    var out = output;
    if (out.length > 6000) out = '${out.substring(0, 6000)}\n… ${trg('(已截断)', '(truncated)')}';
    return _ToolInfo(
      verb: verb,
      summary: summary.replaceAll('\n', ' ').trim(),
      code: code,
      icon: icon,
      color: color,
      status: status,
      inputText: inputText,
      outputText: out,
      added: added,
      removed: removed,
    );
  }

  static (int, int) _lineDelta(String oldText, String newText) {
    final oldLines = oldText.isEmpty ? const <String>[] : oldText.split('\n');
    final newLines = newText.isEmpty ? const <String>[] : newText.split('\n');
    final counts = <String, int>{};
    for (final l in oldLines) {
      counts[l] = (counts[l] ?? 0) + 1;
    }
    var common = 0;
    for (final l in newLines) {
      final n = counts[l] ?? 0;
      if (n > 0) {
        common++;
        counts[l] = n - 1;
      }
    }
    return (newLines.length - common, oldLines.length - common);
  }
}
