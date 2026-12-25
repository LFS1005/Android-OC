import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../api/models.dart';
import '../state/catalog_state.dart';
import '../state/chat_state.dart';
import '../state/sessions_state.dart';
import '../state/appearance_state.dart';
import '../theme/app_theme.dart';
import '../feel/feel.dart';
import '../l10n/app_strings.dart';
import 'action_cards.dart';
import 'image_viewer.dart';
import 'liquid_glass.dart';
import 'message_view.dart';
import 'providers_page.dart';

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  static final _whitespace = RegExp(r'\s');

  final _input = TextEditingController();
  final _scroll = ScrollController();
  String _signature = '';
  bool _slash = false;
  bool _hasText = false;
  bool _showJump = false;
  bool _follow = true;
  int _snapToken = 0;
  Timer? _tick;
  Timer? _revertTimer;
  bool _revertVisible = false;
  bool _wasReverted = false;
  double _bottomHeight = 0;
  double _topHeight = 0;
  final List<OcAttachment> _images = [];
  Widget? _cachedInputRow;
  String _cachedInputRowKey = '';
  Widget? _cachedComposer;
  String _cachedComposerKey = '';

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInputChanged);
    _scroll.addListener(_onScroll);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final chat = ref.read(chatProvider(widget.sessionId));
      if (chat.running) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _revertTimer?.cancel();
    _input.removeListener(_onInputChanged);
    _scroll.removeListener(_onScroll);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final remaining = _scroll.position.maxScrollExtent - _scroll.position.pixels;
    final show = remaining > 220;
    final follow = remaining < 120;
    if (show != _showJump || follow != _follow) {
      setState(() {
        _showJump = show;
        _follow = follow;
      });
    }
  }

  void _onInputChanged() {
    final slash = _input.text.startsWith('/') && !_whitespace.hasMatch(_input.text);
    final hasText = _input.text.trim().isNotEmpty;
    if (slash != _slash || hasText != _hasText) {
      setState(() {
        _slash = slash;
        _hasText = hasText;
      });
    }
  }

  void _jumpToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
    _snapToBottom(remaining: 2);
  }

  void _snapToBottom({int remaining = 3}) {
    final token = ++_snapToken;
    void pass(int left) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || token != _snapToken || !_scroll.hasClients) return;
        final position = _scroll.position;
        final target = position.maxScrollExtent;
        if ((position.pixels - target).abs() > 0.5) position.jumpTo(target);
        if (left > 1) pass(left - 1);
      });
    }
    pass(remaining);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appearanceProvider);
    final chat = ref.watch(chatProvider(widget.sessionId));
    final sessions = ref.watch(sessionsProvider);
    final catalog = ref.watch(catalogProvider).value;
    final session = _findSession(sessions.sessions);
    final modelInfo = _currentModel(chat, catalog, session);
    final usage = _usage(chat);
    final signature =
        '${chat.messages.length}|${chat.running}|${chat.messages.isEmpty ? 0 : chat.messages.last.parts.length}|${chat.messages.isEmpty ? 0 : (chat.messages.last.parts.isEmpty ? 0 : (chat.messages.last.parts.last['text']?.toString().length ?? 0))}';
    if (signature != _signature) {
      _signature = signature;
      if (_follow) _snapToBottom();
    }
    final lastAssistantIndex = chat.messages.lastIndexWhere((m) => m.role == 'assistant');
    final inputText = _input.text;
    final slashQuery =
        inputText.startsWith('/') && !_whitespace.hasMatch(inputText) ? inputText.substring(1).toLowerCase() : null;
    final commands = slashQuery == null
        ? const <OcCommand>[]
        : catalog?.commands
                .where((c) => slashQuery.isEmpty || c.name.toLowerCase().contains(slashQuery))
                .toList() ??
            const <OcCommand>[];
    if (chat.reverted && !_wasReverted) {
      _wasReverted = true;
      _armRevertBanner();
    } else if (!chat.reverted && _wasReverted) {
      _wasReverted = false;
      _revertTimer?.cancel();
      _revertVisible = false;
    }
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: OcBackdrop(
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: chat.loading && chat.messages.isEmpty
                    ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
                    : chat.messages.isEmpty
                        ? _welcome()
                        : ListView.builder(
                            controller: _scroll,
                            padding: EdgeInsets.fromLTRB(14, _topHeight + 6, 14, _bottomHeight + 18),
                            itemCount: chat.messages.length,
                            itemBuilder: (context, index) {
                              final message = chat.messages[index];
                              final isLastAssistant = index == lastAssistantIndex;
                              return MessageView(
                                key: ValueKey(message.id),
                                message: message,
                                forking: chat.forkingMessageID == message.id,
                                isLastAssistant: isLastAssistant,
                                onFork: message.role == 'assistant' ? () => _fork(message) : null,
                                onRevert: message.role == 'user' ? () => _revert(message) : null,
                                onRegenerate: message.role == 'assistant' && isLastAssistant ? _regenerate : null,
                              );
                            },
                          ),
              ),
              if (_showJump)
                Positioned(
                  right: 8,
                  bottom: _bottomHeight + 10,
                  child: _glassCircle(
                    icon: Icons.arrow_downward_rounded,
                    tooltip: context.tr('回到底部'),
                    onTap: _jumpToBottom,
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _MeasureSize(
                  onChange: (size) {
                    if ((size.height - _bottomHeight).abs() > 0.5 && mounted) {
                      setState(() => _bottomHeight = size.height);
                      if (_follow) _snapToBottom(remaining: 2);
                    }
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (chat.permissions.isNotEmpty || chat.questions.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 300),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                            child: Column(
                              children: [
                                for (final q in chat.questions)
                                  QuestionCard(
                                    key: ValueKey('q-${q.id}'),
                                    request: q,
                                    onAnswer: (answers) => ref
                                        .read(chatProvider(widget.sessionId).notifier)
                                        .answerQuestion(q.id, answers),
                                    onReject: () =>
                                        ref.read(chatProvider(widget.sessionId).notifier).rejectQuestion(q.id),
                                  ),
                                for (final p in chat.permissions)
                                  PermissionCard(
                                    key: ValueKey('p-${p.id}'),
                                    permission: p,
                                    onReply: (reply) => ref
                                        .read(chatProvider(widget.sessionId).notifier)
                                        .replyPermission(p.id, reply),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      _composer(chat, commands, catalog, modelInfo),
                    ],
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
                      if (_follow) _snapToBottom(remaining: 2);
                    }
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _header(context, chat, session, catalog, modelInfo, usage),
                      if (chat.reverted && _revertVisible) _revertBanner(chat),
                      if (chat.error != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                          decoration: BoxDecoration(
                            color: OcColors.red.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: OcColors.red.withValues(alpha: 0.35)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: SelectableText(chat.error!,
                                    maxLines: 3,
                                    style: const TextStyle(color: OcColors.red, fontSize: 12)),
                              ),
                              IconButton(
                                iconSize: 16,
                                visualDensity: VisualDensity.compact,
                                onPressed: () => ref.read(chatProvider(widget.sessionId).notifier).clearError(),
                                icon: const Icon(Icons.close_rounded, color: OcColors.red),
                              ),
                            ],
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
    );
  }

  void _armRevertBanner() {
    _revertTimer?.cancel();
    _revertVisible = true;
    _revertTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _revertVisible = false);
    });
  }

  OcModelInfo? _currentModel(ChatState chat, CatalogState? catalog, OcSession? session) =>
      _currentModelOf(chat, catalog, session);

  OcSession? _findSession(List<OcSession> sessions) => _findSessionIn(sessions, widget.sessionId);

  Widget _revertBanner(ChatState chat) {
    return LiquidGlass(
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      borderRadius: 22,
      blur: 0,
      tint: OcColors.amber,
      child: Row(
        children: [
          const Icon(Icons.undo_rounded, size: 16, color: OcColors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(context.tr('已撤回到该消息，后续消息已隐藏；可在输入框修改后重新发送'),
                style: const TextStyle(color: OcColors.amber, fontSize: 12)),
          ),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              foregroundColor: OcColors.amber,
            ),
            onPressed: () => ref.read(chatProvider(widget.sessionId).notifier).unrevert(),
            child: Text(context.tr('恢复'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, ChatState chat, OcSession? session, CatalogState? catalog,
      OcModelInfo? modelInfo, (int, int) usage) {
    final modelLabel = modelInfo?.name.isNotEmpty == true
        ? modelInfo!.name
        : (chat.model?.modelID ?? (session?.modelLabel.isNotEmpty == true ? session!.modelLabel : context.tr('默认模型')));
    final ctx = modelInfo?.contextLimit ?? 0;
    final used = usage.$1 > 0 ? usage.$1 : (session?.totalTokens ?? 0);
    final speed = usage.$2;
    final dotColor = chat.running ? OcColors.amber : OcColors.green;
    final subtitleParts = <String>[
      'OpenCode',
      modelLabel,
      if (used > 0 && ctx > 0) '${formatTokens(used)}/${formatTokens(ctx)}' else if (ctx > 0) '0/${formatTokens(ctx)}' else if (used > 0) formatTokens(used),
      if (speed > 0) '$speed tok/s',
    ];
    final subtitle = subtitleParts.join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        children: [
          _glassCircle(
            icon: Icons.arrow_back_rounded,
            tooltip: context.tr('返回'),
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _glassSurface(
              radius: 26,
              blur: 12,
              interactive: true,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(26),
                  onTap: catalog == null ? null : () => _pickModel(chat, catalog, session),
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session == null || session.title.isEmpty ? context.tr('新对话') : session.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.25, color: OcColors.text),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Container(width: 6, height: 6, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, height: 1.2, color: OcColors.faint),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _glassCircle(
            icon: Icons.add_comment_outlined,
            tooltip: context.tr('新建对话'),
            onTap: _newChat,
          ),
        ],
      ),
    );
  }

  (int, int) _usage(ChatState chat) => _usageOf(chat);

  Widget _glassPanel({required Widget child, double radius = 28}) {
    return _glassSurface(radius: radius, blur: 12, child: child);
  }

  Widget _capsuleDivider() => Container(
        width: 0.8,
        height: 14,
        color: Colors.white.withValues(alpha: 0.14),
      );

  Widget _modeMetricsCapsule(BuildContext buildContext, {
    required ChatState chat,
    required CatalogState? catalog,
    required String agentLabel,
    required int used,
    required int ctx,
    required int speed,
  }) {
    final ratio = ctx > 0 ? (used / ctx).clamp(0.0, 1.0) : 0.0;
    final ringColor = ratio >= 0.9
        ? OcColors.red
        : ratio >= 0.72
            ? OcColors.amber
            : OcColors.accent;
    final capsule = CustomPaint(
      foregroundPainter: ctx > 0 ? _CapsuleRingPainter(progress: ratio, color: ringColor) : null,
      child: _glassSurface(
        radius: 999,
        blur: 0,
        shadow: false,
        interactive: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _pickAgent(chat, catalog),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 5, 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.shield_outlined, size: 14, color: OcColors.muted),
                      const SizedBox(width: 5),
                      Text(agentLabel,
                          style: const TextStyle(fontSize: 12.5, color: OcColors.text, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 1),
                      const Icon(Icons.chevron_right_rounded, size: 15, color: OcColors.faint),
                    ],
                  ),
                ),
              ),
              _capsuleDivider(),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _pickPermissionMode(chat),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.security_rounded, size: 14, color: OcColors.muted),
                      const SizedBox(width: 5),
                      Text(_permissionModeLabel(buildContext, chat.permissionMode),
                          style: const TextStyle(fontSize: 12.5, color: OcColors.text, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 1),
                      const Icon(Icons.chevron_right_rounded, size: 15, color: OcColors.faint),
                    ],
                  ),
                ),
              ),
              if (speed > 0) _capsuleDivider(),
              if (speed > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt_rounded, size: 13, color: OcColors.accent),
                      const SizedBox(width: 2),
                      Text(
                        '$speed tok/s',
                        style: const TextStyle(
                            fontSize: 11, color: OcColors.muted, fontFamily: 'JetBrainsMono'),
                      ),
                    ],
                  ),
                ),
              if (ctx > 0) _capsuleDivider(),
              if (ctx > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 9, 4),
                  child: Text(
                    '${used > 0 ? formatTokens(used) : '0'}/${formatTokens(ctx)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: OcColors.text,
                      fontFamily: 'JetBrainsMono',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: capsule);
  }

  String _permissionModeLabel(BuildContext context, ChatPermissionMode mode) => switch (mode) {
        ChatPermissionMode.chatOnly => context.tr('对话（禁用tools）'),
        ChatPermissionMode.ask => context.tr('正常询问'),
        ChatPermissionMode.autoAllow => context.tr('自动允许'),
      };

  String _permissionModeDescription(BuildContext context, ChatPermissionMode mode) => switch (mode) {
        ChatPermissionMode.chatOnly => context.tr('只进行纯对话，不调用任何工具'),
        ChatPermissionMode.ask => context.tr('工具需要授权时弹出确认'),
        ChatPermissionMode.autoAllow => context.tr('自动允许工具权限申请'),
      };

  void _pickPermissionMode(ChatState chat) {
    Feel.tap();
    showGlassSheet<void>(
      context,
      height: MediaQuery.of(context).size.height * 0.44,
      child: Builder(builder: (context) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Row(
                children: [
                  Icon(Icons.security_rounded, size: 18, color: OcColors.accent),
                  const SizedBox(width: 8),
                  Text(context.tr('权限选择'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final mode in ChatPermissionMode.values)
                    ListTile(
                      title: Text(_permissionModeLabel(context, mode), style: const TextStyle(fontSize: 13.5)),
                      subtitle: Text(
                        _permissionModeDescription(context, mode),
                        style: const TextStyle(fontSize: 11.5, color: OcColors.muted),
                      ),
                      trailing: chat.permissionMode == mode
                          ? Icon(Icons.check_rounded, size: 18, color: OcColors.accent)
                          : null,
                      onTap: () {
                        Feel.tick();
                        ref.read(chatProvider(widget.sessionId).notifier).setPermissionMode(mode);
                        Navigator.pop(context);
                      },
                    ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _composer(ChatState chat, List<OcCommand> commands, CatalogState? catalog, OcModelInfo? modelInfo) {
    final visionWarning = _images.isNotEmpty && modelInfo != null && !modelInfo.attachment;
    final imagesKey = _images.isEmpty ? '' : _images.map((a) => identityHashCode(a)).join(',');
    final commandsKey = _slash && commands.isNotEmpty ? commands.map((c) => c.name).join(',') : '';
    final key = '$currentLanguageCode|${OcColors.accent.toARGB32()}|${OcGlass.transparency}|${OcGlass.highlight}'
        '|$visionWarning|$imagesKey|${_images.length}|$_slash|$commandsKey'
        '|${chat.running}|${chat.stopping}|${chat.sending}|$_hasText';
    if (_cachedComposer == null || _cachedComposerKey != key) {
      _cachedComposerKey = key;
      _cachedComposer = _buildComposer(context, chat, commands, visionWarning);
    }
    return _cachedComposer!;
  }

  Widget _buildComposer(BuildContext context, ChatState chat, List<OcCommand> commands, bool visionWarning) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: _glassPanel(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_images.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                    height: 72,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _images.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final a = _images[index];
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => showOcImageViewer(
                                context,
                                bytes: a.bytes,
                                label: a.filename,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.memory(a.bytes, width: 72, height: 72, fit: BoxFit.cover),
                              ),
                            ),
                            Positioned(
                              right: -6,
                              top: -6,
                              child: InkWell(
                                onTap: () => setState(() => _images.removeAt(index)),
                                customBorder: const CircleBorder(),
                                child: Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: OcColors.surfaceSolid,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: OcColors.border, width: 0.8),
                                  ),
                                  child: const Icon(Icons.close_rounded, size: 14, color: OcColors.text),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              if (visionWarning)
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 14, color: OcColors.amber),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          context.tr('当前模型不支持图片输入，请切换到带「识图」标记的模型'),
                          style: const TextStyle(fontSize: 11.5, color: OcColors.amber, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_slash && commands.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                    height: 34,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: commands.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (context, index) {
                        final command = commands[index];
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            _input.text = '/${command.name} ';
                            _input.selection = TextSelection.collapsed(offset: _input.text.length);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            alignment: Alignment.center,
                            decoration: ocPill(),
                            child: Text('/${command.name}', style: const TextStyle(fontSize: 12, color: OcColors.text)),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _ComposerMetrics(
                      sessionId: widget.sessionId,
                      builder: (buildContext, chat, catalog, agentLabel, used, ctx, speed) =>
                          _modeMetricsCapsule(
                        buildContext,
                        chat: chat,
                        catalog: catalog,
                        agentLabel: agentLabel,
                        used: used,
                        ctx: ctx,
                        speed: speed,
                      ),
                    ),
                  ],
                ),
              ),
              _inputRow(context, chat),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inputRow(BuildContext context, ChatState chat) {
    final key = '$currentLanguageCode|${OcColors.accent.toARGB32()}|${chat.running}|${chat.stopping}|${chat.sending}|$_hasText|${_images.isNotEmpty}';
    if (_cachedInputRow == null || _cachedInputRowKey != key) {
      _cachedInputRowKey = key;
      _cachedInputRow = Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.13),
              Colors.white.withValues(alpha: 0.04),
              OcColors.accent.withValues(alpha: 0.08),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.17), width: 0.9),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _composerKey(
              icon: Icons.add_rounded,
              tooltip: context.tr('更多操作'),
              onTap: _openPlusMenu,
            ),
            const SizedBox(width: 2),
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                cursorColor: OcColors.accent,
                textAlignVertical: TextAlignVertical.center,
                style: const TextStyle(fontSize: 15, height: 1.35, color: OcColors.text),
                decoration: InputDecoration(
                  hintText: context.tr('给 OpenCode 发消息…'),
                  filled: false,
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.fromLTRB(6, 9, 6, 9),
                ),
              ),
            ),
            const SizedBox(width: 2),
            if (chat.running)
              _composerKey(
                icon: Icons.stop_rounded,
                tooltip: context.tr('停止'),
                color: OcColors.red,
                busy: chat.stopping,
                onTap: chat.stopping ? null : () => ref.read(chatProvider(widget.sessionId).notifier).stop(),
              )
            else
              _composerKey(
                icon: Icons.arrow_upward_rounded,
                tooltip: context.tr('发送'),
                filled: _hasText || _images.isNotEmpty,
                busy: chat.sending,
                onTap: (_hasText || _images.isNotEmpty) && !chat.sending ? _send : null,
              ),
          ],
        ),
      );
    }
    return _cachedInputRow!;
  }

  Widget _composerKey({
    required IconData icon,
    required String tooltip,
    VoidCallback? onTap,
    bool filled = false,
    bool busy = false,
    Color? color,
  }) {
    final fg = color ?? (filled ? OcColors.onAccent : OcColors.muted);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: filled
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF9AD6FF), OcColors.accent],
                  )
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Colors.white.withValues(alpha: 0.15), Colors.white.withValues(alpha: 0.05)],
                  ),
            border: filled ? null : Border.all(color: Colors.white.withValues(alpha: 0.16), width: 0.8),
          ),
          child: Center(
            child: busy
                ? SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(strokeWidth: 2, color: filled ? OcColors.onAccent : OcColors.faint),
                  )
                : Icon(icon, size: 20, color: fg),
          ),
        ),
      ),
    );
  }

  Future<void> _openPlusMenu() async {
    final chat = ref.read(chatProvider(widget.sessionId));
    Feel.press();
    final value = await showGlassSheet<String>(
      context,
      isScrollControlled: false,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.image_outlined, size: 20),
                title: Text(context.tr('添加图片'), style: const TextStyle(fontSize: 14)),
                onTap: () {
                  Feel.tap();
                  Navigator.pop(context, 'image');
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined, size: 20),
                title: Text(context.tr('拍照'), style: const TextStyle(fontSize: 14)),
                onTap: () {
                  Feel.tap();
                  Navigator.pop(context, 'camera');
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.compress_rounded, size: 20),
                title: Text(context.tr('压缩上下文'), style: const TextStyle(fontSize: 14)),
                onTap: () {
                  Feel.tap();
                  Navigator.pop(context, 'compact');
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined, size: 20),
                title: Text(context.tr('分享会话'), style: const TextStyle(fontSize: 14)),
                onTap: () {
                  Feel.tap();
                  Navigator.pop(context, 'share');
                },
              ),
              if (chat.todos.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.checklist_rounded, size: 20),
                  title: Text(context.tr('任务清单'), style: const TextStyle(fontSize: 14)),
                  onTap: () {
                  Feel.tap();
                  Navigator.pop(context, 'todos');
                },
                ),
              ListTile(
                leading: const Icon(Icons.tune_rounded, size: 20),
                title: Text(context.tr('管理模型'), style: const TextStyle(fontSize: 14)),
                onTap: () {
                  Feel.tap();
                  Navigator.pop(context, 'models');
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || value == null) return;
    if (value == 'image') {
      await _pickImages();
      return;
    }
    if (value == 'camera') {
      await _pickImages(camera: true);
      return;
    }
    final notifier = ref.read(chatProvider(widget.sessionId).notifier);
    if (value == 'compact') {
      final current = ref.read(chatProvider(widget.sessionId));
      final session = _findSessionIn(ref.read(sessionsProvider).sessions, widget.sessionId);
      final model = _currentModelOf(current, ref.read(catalogProvider).value, session);
      final ok = await notifier.summarize(
        fallbackModel: model == null ? null : OcModelRef(model.providerID, model.id),
      );
      if (mounted && ok) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('已请求压缩上下文，完成后自动更新'))));
      }
    } else if (value == 'share') {
      await notifier.toggleShare(true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('已开启会话分享'))));
      }
    } else if (value == 'todos') {
      _showTodos(chat);
    } else if (value == 'models') {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProvidersPage()));
      ref.invalidate(catalogProvider);
    }
  }

  void _send() {
    final text = _input.text.trim();
    final attachments = List<OcAttachment>.of(_images);
    if (text.isEmpty && attachments.isEmpty) return;
    if (attachments.isNotEmpty) {
      final chat = ref.read(chatProvider(widget.sessionId));
      final catalog = ref.read(catalogProvider).value;
      final session = _findSession(ref.read(sessionsProvider).sessions);
      final modelInfo = _currentModel(chat, catalog, session);
      if (modelInfo != null && !modelInfo.attachment) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('当前模型不支持图片输入，请先切换到带「识图」标记的模型'))),
        );
        return;
      }
    }
    Feel.send();
    _input.clear();
    setState(() => _images.clear());
    _follow = true;
    FocusScope.of(context).unfocus();
    ref.read(chatProvider(widget.sessionId).notifier).send(text, attachments: attachments);
  }

  Future<void> _pickImages({bool camera = false}) async {
    try {
      final picker = ImagePicker();
      final files = <XFile>[];
      if (camera) {
        final f = await picker.pickImage(source: ImageSource.camera, imageQuality: 88);
        if (f != null) files.add(f);
      } else {
        files.addAll(await picker.pickMultiImage(imageQuality: 88));
      }
      if (files.isEmpty) return;
      final added = <OcAttachment>[];
      for (final f in files) {
        if (_images.length + added.length >= 6) break;
        final bytes = await f.readAsBytes();
        final name = f.name.isEmpty ? 'image_${DateTime.now().millisecondsSinceEpoch}.jpg' : f.name;
        var mime = f.mimeType ?? '';
        if (mime.isEmpty) {
          final lower = name.toLowerCase();
          mime = lower.endsWith('.png')
              ? 'image/png'
              : lower.endsWith('.webp')
                  ? 'image/webp'
                  : lower.endsWith('.gif')
                      ? 'image/gif'
                      : 'image/jpeg';
        }
        added.add(OcAttachment(filename: name, mime: mime, bytes: bytes));
      }
      if (!mounted || added.isEmpty) return;
      setState(() => _images.addAll(added));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tx('选择图片失败: $e', 'Failed to pick image: $e'))));
      }
    }
  }

  void _pickModel(ChatState chat, CatalogState catalog, OcSession? session) {
    Feel.tap();
    showGlassSheet<void>(
      context,
      height: MediaQuery.of(context).size.height * 0.72,
      child: Builder(builder: (context) {
        final providers = catalog.providers;
        return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 10, 8),
                child: Row(
                  children: [
                    Icon(Icons.memory_rounded, size: 18, color: OcColors.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(context.tr('选择模型'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        Navigator.pop(context);
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const ProvidersPage()),
                        );
                        ref.invalidate(catalogProvider);
                      },
                      icon: const Icon(Icons.tune_rounded, size: 17),
                      label: Text(context.tr('管理模型'), style: const TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    ListTile(
                      title: Text(context.tr('默认模型'), style: const TextStyle(fontSize: 13.5)),
                      subtitle: Text(context.tr('使用服务器配置的默认模型'),
                          style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
                      trailing: chat.model == null
                          ? Icon(Icons.check_rounded, size: 18, color: OcColors.accent)
                          : null,
                      onTap: () {
                        Feel.tick();
                        ref.read(chatProvider(widget.sessionId).notifier).setModel(null);
                        Navigator.pop(context);
                      },
                    ),
                    const Divider(height: 1),
                    for (final provider in providers)
                      if (provider.models.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                          child: Row(
                            children: [
                              Text(provider.name.isEmpty ? provider.id : provider.name,
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: OcColors.muted)),
                              const SizedBox(width: 6),
                              if (provider.isCustom)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: OcColors.green.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(context.tr('自定义'), style: const TextStyle(fontSize: 9.5, color: OcColors.green)),
                                ),
                            ],
                          ),
                        ),
                        for (final model in provider.models)
                          ListTile(
                            dense: true,
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(model.name.isEmpty ? model.id : model.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13.5)),
                                ),
                                if (model.reasoning) ...[
                                  const SizedBox(width: 6),
                                  _Tag(label: context.tr('思考'), color: OcColors.amber),
                                ],
                                if (model.attachment) ...[
                                  const SizedBox(width: 4),
                                  _Tag(label: context.tr('识图'), color: OcColors.green),
                                ],
                              ],
                            ),
                            subtitle: Text(
                              [
                                model.id,
                                if (model.contextLimit > 0) context.tx('${formatTokens(model.contextLimit)} 上下文', '${formatTokens(model.contextLimit)} context'),
                              ].join(' · '),
                              style: const TextStyle(fontSize: 11.5, color: OcColors.muted),
                            ),
                            trailing: chat.model?.providerID == model.providerID &&
                                    chat.model?.modelID == model.id
                                ? Icon(Icons.check_rounded, size: 18, color: OcColors.accent)
                                : null,
                            onTap: () {
                              Feel.tick();
                              ref
                                  .read(chatProvider(widget.sessionId).notifier)
                                  .setModel(OcModelRef(model.providerID, model.id));
                              Navigator.pop(context);
                            },
                          ),
                      ],
                  ],
                ),
              ),
            ],
        );
      }),
    );
  }

  void _pickAgent(ChatState chat, CatalogState? catalog) {
    Feel.tap();
    final agents = [...?catalog?.agents];
    OcAgent? find(String name) {
      for (final a in agents) {
        if (a.name.toLowerCase() == name) return a;
      }
      return null;
    }

    final build = find('build') ?? const OcAgent(name: 'build', description: '', mode: 'primary');
    final plan = find('plan') ?? const OcAgent(name: 'plan', description: '', mode: 'primary');
    final ordered = [
      build,
      plan,
      ...agents.where((a) {
        final name = a.name.toLowerCase();
        return name != 'build' && name != 'plan';
      }),
    ];
    showGlassSheet<void>(
      context,
      height: MediaQuery.of(context).size.height * 0.58,
      child: Builder(builder: (context) {
        return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Row(
                  children: [
                    Icon(Icons.smart_toy_outlined, size: 18, color: OcColors.accent),
                    SizedBox(width: 8),
                    Text(context.tr('选择 Agent'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final agent in ordered)
                      Builder(builder: (_) {
                        final name = agent.name.toLowerCase();
                        final color = name == 'build'
                            ? OcColors.defaultAccent
                            : name == 'plan'
                                ? OcColors.amber
                                : OcColors.text;
                        final selected = name == 'build'
                            ? chat.agent == null || chat.agent!.isEmpty || chat.agent!.toLowerCase() == 'build'
                            : chat.agent == agent.name;
                        return ListTile(
                          title: Text(agent.name,
                              style: TextStyle(fontSize: 13.5, color: color, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            agent.description.isEmpty ? agent.mode.isEmpty ? name : agent.mode : agent.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: OcColors.muted),
                          ),
                          trailing: selected
                              ? Icon(Icons.check_rounded, size: 18, color: color)
                              : null,
                          onTap: () {
                            Feel.tick();
                            ref.read(chatProvider(widget.sessionId).notifier).setAgent(agent.name);
                            Navigator.pop(context);
                          },
                        );
                      }),
                  ],
                ),
              ),
            ],
        );
      }),
    );
  }

  void _showTodos(ChatState chat) {
    Feel.press();
    showGlassSheet<void>(
      context,
      isScrollControlled: false,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.checklist_rounded, size: 18, color: OcColors.accent),
                  SizedBox(width: 8),
                  Text(context.tr('任务清单'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final todo in chat.todos)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                switch (todo.status) {
                                  'completed' => Icons.check_circle_rounded,
                                  'in_progress' => Icons.timelapse_rounded,
                                  'cancelled' => Icons.cancel_outlined,
                                  _ => Icons.radio_button_unchecked_rounded,
                                },
                                size: 17,
                                color: switch (todo.status) {
                                  'completed' => OcColors.green,
                                  'in_progress' => OcColors.amber,
                                  'cancelled' => OcColors.muted,
                                  _ => OcColors.muted,
                                },
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  todo.content,
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.4,
                                    decoration: todo.status == 'completed'
                                        ? TextDecoration.lineThrough
                                        : null,
                                    color: todo.status == 'completed' ? OcColors.muted : OcColors.text,
                                  ),
                                ),
                              ),
                            ],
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
    );
  }

  Widget _glassSurface({
    required Widget child,
    double radius = 22,
    double blur = 0,
    bool shadow = true,
    Color? tint,
    bool interactive = false,
  }) {
    return LiquidGlass(
      borderRadius: radius,
      blur: blur,
      shadow: shadow,
      tint: tint,
      interactive: interactive,
      child: child,
    );
  }

  Widget _glassCircle({required IconData icon, required String tooltip, VoidCallback? onTap}) {
    return Tooltip(
      message: tooltip,
      child: _glassSurface(
        radius: 22,
        blur: 0,
        interactive: true,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap == null
                  ? null
                  : () {
                      Feel.tap();
                      onTap();
                    },
              customBorder: const CircleBorder(),
              child: Icon(icon, size: 21, color: OcColors.text),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _newChat() async {
    final created = await ref.read(sessionsProvider.notifier).create(model: ref.read(chatProvider(widget.sessionId)).model);
    if (!mounted || created == null) return;
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ChatPage(sessionId: created.id)));
  }

  Future<void> _fork(OcMessage message) async {
    final notifier = ref.read(chatProvider(widget.sessionId).notifier);
    final messages = ref.read(chatProvider(widget.sessionId)).messages;
    final index = messages.indexWhere((m) => m.id == message.id);
    final forkAt = index >= 0 && index + 1 < messages.length ? messages[index + 1].id : null;
    final created = await notifier.forkFromMessage(message.id, forkAtMessageID: forkAt);
    if (!mounted) return;
    if (created == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('Fork 失败，请查看错误信息'))));
      return;
    }
    ref.read(sessionsProvider.notifier).refresh();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatPage(sessionId: created.id)));
  }

  Future<void> _revert(OcMessage message) async {
    final notifier = ref.read(chatProvider(widget.sessionId).notifier);
    final text = await notifier.revertToMessage(message.id);
    if (!mounted) return;
    if (text == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('撤回失败，请查看错误信息'))));
      return;
    }
    _input.text = text;
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    setState(() {
      _wasReverted = true;
      _armRevertBanner();
    });
    FocusScope.of(context).requestFocus(FocusNode());
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('已撤回，内容已填入输入框'))));
  }

  void _regenerate() {
    ref.read(chatProvider(widget.sessionId).notifier).regenerateLast();
  }

  Widget _welcome() {
    final hints = [context.tr('解释这个仓库的结构'), context.tr('修复构建错误'), context.tr('为这个模块写测试')];
    return ListView(
      padding: EdgeInsets.fromLTRB(28, _topHeight + 40, 28, _bottomHeight + 20),
      children: [
        Icon(Icons.tips_and_updates_outlined, size: 44, color: OcColors.accent),
        const SizedBox(height: 16),
        Center(
          child: Text(context.tr('开始对话'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: OcColors.text)),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text(context.tr('OpenCode 可以在当前项目里读取、修改和运行代码'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: OcColors.muted, fontSize: 12.5, height: 1.5)),
        ),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hint in hints)
              ActionChip(
                label: Text(hint, style: const TextStyle(fontSize: 12)),
                backgroundColor: OcColors.surface,
                side: const BorderSide(color: OcColors.border),
                onPressed: () {
                  _input.text = hint;
                  _input.selection = TextSelection.collapsed(offset: hint.length);
                },
              ),
          ],
        ),
      ],
    );
  }

}

typedef _ComposerMetricsBuilder = Widget Function(
  BuildContext context,
  ChatState chat,
  CatalogState? catalog,
  String agentLabel,
  int used,
  int ctx,
  int speed,
);

class _ComposerMetrics extends ConsumerWidget {
  const _ComposerMetrics({required this.sessionId, required this.builder});

  final String sessionId;
  final _ComposerMetricsBuilder builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(chatProvider(sessionId));
    final catalog = ref.watch(catalogProvider).value;
    final sessions = ref.watch(sessionsProvider).sessions;
    final session = _findSessionIn(sessions, sessionId);
    final modelInfo = _currentModelOf(chat, catalog, session);
    final usage = _usageOf(chat);
    final agentLabel = chat.agent == null || chat.agent!.isEmpty ? 'build' : chat.agent!;
    return builder(
      context,
      chat,
      catalog,
      agentLabel,
      usage.$1,
      modelInfo?.contextLimit ?? 0,
      usage.$2,
    );
  }
}

class _CapsuleRingPainter extends CustomPainter {
  _CapsuleRingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 4 || size.height <= 4) return;
    final rect = Offset(1.3, 1.3) & Size(size.width - 2.6, size.height - 2.6);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2));
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: 0.10);
    canvas.drawRRect(rrect, track);
    if (progress <= 0) return;
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: [color.withValues(alpha: 0.55), color],
      ).createShader(rect);
    final fraction = progress.clamp(0.0, 1.0);
    for (final metric in path.computeMetrics()) {
      final length = metric.length * fraction;
      if (length > 0) canvas.drawPath(metric.extractPath(0, length), paint);
    }
  }

  @override
  bool shouldRepaint(_CapsuleRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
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

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: TextStyle(fontSize: 9.5, color: color)),
    );
  }
}
OcModelInfo? _currentModelOf(ChatState chat, CatalogState? catalog, OcSession? session) {
  if (catalog == null) return null;
  OcModelInfo? find(String? providerID, String? modelID) {
    if (providerID == null || modelID == null || providerID.isEmpty || modelID.isEmpty) return null;
    return catalog.modelByIds(providerID, modelID);
  }

  final direct = catalog.model(chat.model);
  if (direct != null) return direct;
  final sessionModel = session?.model;
  if (sessionModel != null) {
    final found = find(
      (sessionModel['providerID'] ?? sessionModel['provider'])?.toString(),
      (sessionModel['id'] ?? sessionModel['modelID'])?.toString(),
    );
    if (found != null) return found;
  }
  for (var i = chat.messages.length - 1; i >= 0; i--) {
    final m = chat.messages[i];
    if (m.role != 'assistant') continue;
    final found = find(m.providerID, m.modelID);
    if (found != null) return found;
  }
  return null;
}

OcSession? _findSessionIn(List<OcSession> sessions, String sessionId) {
  for (final s in sessions) {
    if (s.id == sessionId) return s;
  }
  return null;
}

(int, int) _usageOf(ChatState chat) {
  int used = 0;
  int speed = 0;
  final messages = chat.messages;
  final lastAssistantIndex = messages.lastIndexWhere((m) => m.role == 'assistant');
  for (var i = messages.length - 1; i >= 0; i--) {
    final m = messages[i];
    if (m.role != 'assistant') continue;
    final tokens = (m.info['tokens'] as Map?)?.cast<String, dynamic>();
    final time = (m.info['time'] as Map?)?.cast<String, dynamic>() ?? const {};
    final created = (time['created'] as num?)?.toInt() ?? m.created;
    final completed = (time['completed'] as num?)?.toInt();
    if (used == 0 && tokens != null) {
      int n(Object? v) => v is num ? v.toInt() : 0;
      final cache = (tokens['cache'] as Map?) ?? const {};
      final input = n(tokens['input']) + n(cache['read']) + n(cache['write']);
      final output = n(tokens['output']) + n(tokens['reasoning']);
      used = input + output;
      if (speed == 0 && created > 0 && output > 0) {
        final end = completed ?? DateTime.now().millisecondsSinceEpoch;
        final seconds = (end - created) / 1000.0;
        if (seconds > 0.25) speed = (output / seconds).round();
      }
    }
    if (speed == 0 && chat.running && i == lastAssistantIndex) {
      var textLen = 0;
      var nonEmpty = 0;
      for (final p in m.parts) {
        if (p['type'] != 'text') continue;
        final t = p['text']?.toString() ?? '';
        if (t.trim().isEmpty) continue;
        textLen += t.length;
        nonEmpty++;
      }
      if (nonEmpty > 1) textLen += (nonEmpty - 1) * 2;
      final est = (textLen / 4).round();
      if (est > 0 && created > 0) {
        final seconds = (DateTime.now().millisecondsSinceEpoch - created) / 1000.0;
        if (seconds > 0.25) speed = (est / seconds).round();
      }
    }
    if (used > 0 && speed > 0) break;
    if (speed > 0 && !chat.running && used > 0) break;
  }
  return (used, speed);
}
