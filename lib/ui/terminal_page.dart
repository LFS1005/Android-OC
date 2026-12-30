import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xterm/xterm.dart';

import '../feel/feel.dart';
import '../l10n/app_strings.dart';
import '../runtime/local_pty.dart';
import '../runtime/local_runtime.dart';
import '../state/appearance_state.dart';
import '../state/event_hub.dart';

const _termBg = Color(0xFF000000);
const _termPanel = Color(0xFF161616);
const _termPanelPressed = Color(0xFF2A2A2A);
const _termBorder = Color(0xFF242424);
const _termFg = Color(0xFFE8E8E8);
const _termMuted = Color(0xFF9A9A9A);
const _termDisabled = Color(0xFF545454);
const _termAccent = Color(0xFF3DDC84);

class _TextSink implements Sink<String> {
  _TextSink(this.onText);

  final void Function(String) onText;

  @override
  void add(String data) {
    if (data.isNotEmpty) onText(data);
  }

  @override
  void close() {}
}

class TerminalPage extends ConsumerStatefulWidget {
  const TerminalPage({super.key});

  @override
  ConsumerState<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends ConsumerState<TerminalPage> {
  final _terminal = Terminal(maxLines: 10000);
  final _controller = TerminalController();
  final _focus = FocusNode();
  final _pty = LocalPtyBridge();
  final _runtime = LocalRuntimeBridge();
  late final ByteConversionSink _decoder;
  StreamSubscription<Map<String, dynamic>>? _sub;

  bool _local = true;
  bool _loading = true;
  bool _ready = false;
  bool _starting = false;
  bool _running = false;
  bool _showKeys = true;
  bool _ctrl = false;
  bool _alt = false;
  double _fontSize = 13;

  final Map<int, Offset> _touchPoints = {};
  double _pinchStartDistance = 0;
  double _pinchStartFontSize = 13;

  int? _longPressPointer;
  Offset? _longPressDownPosition;
  DateTime? _longPressDownAt;
  bool _longPressCancelled = false;

  String? _error;
  int? _exitCode;

  @override
  void initState() {
    super.initState();
    final api = ref.read(apiProvider);
    final host = api?.base.host ?? '';
    _local = host == '127.0.0.1' || host == 'localhost' || host == '::1';
    _decoder = const Utf8Decoder(allowMalformed: true).startChunkedConversion(
      _TextSink((text) => _terminal.write(text)),
    );
    _terminal.onOutput = _handleTerminalOutput;
    _terminal.onResize = (cols, rows, _, _) {
      if (_running || _starting) _pty.resize(cols, rows);
    };
    _sub = _pty.events().listen(_onEvent, onError: (_) {});
    _boot();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _pty.stop();
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    if (!_local) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    var ready = false;
    String? error;
    try {
      final status = await _runtime.status();
      ready = status['phase'] == 'ready';
      if (!ready) {
        error = trg(
          '本机容器未启动：请先在首页启动本机容器',
          'Local container is not running; start it on the home screen first',
        );
      }
    } catch (_) {
      error = trg('无法读取本机容器状态', 'Unable to read local container status');
    }
    if (!mounted) return;
    setState(() {
      _ready = ready;
      _loading = false;
      _error = error;
    });
    if (ready) await _startShell();
  }

  Future<void> _startShell() async {
    if (!_ready || _starting) return;
    setState(() {
      _starting = true;
      _running = false;
      _error = null;
      _exitCode = null;
      _ctrl = false;
      _alt = false;
    });
    final cols = _terminal.viewWidth > 0 ? _terminal.viewWidth : 80;
    final rows = _terminal.viewHeight > 0 ? _terminal.viewHeight : 24;
    final ok = await _pty.start(cols: cols, rows: rows, cwd: '/root');
    if (!mounted) return;
    setState(() {
      _starting = false;
      if (!ok) {
        _running = false;
        _error = trg(
          '终端启动失败，请确认本机容器正在运行',
          'Terminal failed to start; confirm the local container is running',
        );
      }
    });
  }

  Future<void> _restart() async {
    Feel.tap();
    await _pty.stop();
    _terminal.write('\r\n');
    await _startShell();
  }

  Future<void> _newSession() async {
    Feel.tap();
    _clearModifiers();
    _controller.clearSelection();
    _terminal.write('\x1b[2J\x1b[H');
    await _restart();
  }

  Future<void> _onEvent(Map<String, dynamic> event) async {
    switch (event['type']) {
      case 'started':
        _pty.resize(_terminal.viewWidth, _terminal.viewHeight);
        if (mounted) {
          setState(() {
            _running = true;
            _starting = false;
            _error = null;
            _exitCode = null;
            _ctrl = false;
            _alt = false;
          });
        }
      case 'output':
        final raw = event['data'];
        if (raw is Uint8List) {
          _decoder.add(raw);
        } else if (raw is List) {
          _decoder.add(raw.whereType<int>().toList(growable: false));
        }
      case 'error':
        if (mounted) {
          setState(() {
            _running = false;
            _starting = false;
            _ctrl = false;
            _alt = false;
            _error = trg('${event['message'] ?? '终端发生错误'}', '${event['message'] ?? 'Terminal error'}');
          });
        }
      case 'exit':
        if (mounted) {
          setState(() {
            _running = false;
            _starting = false;
            _ctrl = false;
            _alt = false;
            _exitCode = event['code'] is int ? event['code'] as int : -1;
          });
        }
    }
  }

  void _clearModifiers() {
    if (!_ctrl && !_alt) return;
    if (!mounted) {
      _ctrl = false;
      _alt = false;
      return;
    }
    setState(() {
      _ctrl = false;
      _alt = false;
    });
  }

  void _toggleCtrl() {
    if (!_running) return;
    Feel.tick();
    setState(() => _ctrl = !_ctrl);
    _focus.requestFocus();
  }

  void _toggleAlt() {
    if (!_running) return;
    Feel.tick();
    setState(() => _alt = !_alt);
    _focus.requestFocus();
  }

  String _withModifiers(String value, bool ctrl, bool alt) {
    var out = value;
    if (ctrl && value.isNotEmpty) {
      final code = value.codeUnitAt(0);
      int? mapped;
      if (code >= 0x61 && code <= 0x7A) {
        mapped = code - 0x60;
      } else if (code >= 0x41 && code <= 0x5A) {
        mapped = code - 0x40;
      } else if (code == 0x20 || code == 0x40) {
        mapped = 0;
      } else if (code >= 0x5B && code <= 0x5F) {
        mapped = code - 0x40;
      } else if (code == 0x2F) {
        mapped = 0x1F;
      } else if (code == 0x3F) {
        mapped = 0x7F;
      }
      if (mapped != null) out = String.fromCharCode(mapped);
    }
    if (alt) out = '\x1b$out';
    return out;
  }

  void _handleTerminalOutput(String data) {
    if (!_running || data.isEmpty) return;
    var payload = data;
    if (_ctrl || _alt) {
      final ctrl = _ctrl;
      final alt = _alt;
      if (data.runes.length == 1 && data.codeUnitAt(0) >= 0x20 && data.codeUnitAt(0) != 0x7F) {
        payload = _withModifiers(data, ctrl, alt);
      } else if (alt) {
        payload = '\x1b$data';
      }
      _clearModifiers();
    }
    _pty.write(payload.replaceAll('\r\n', '\r').replaceAll('\n', '\r'));
  }

  void _sendKey(TerminalKey key) {
    if (!_running) return;
    final ctrl = _ctrl;
    final alt = _alt;
    if (ctrl || alt) _clearModifiers();
    Feel.tick();
    _terminal.keyInput(key, ctrl: ctrl, alt: alt);
    _focus.requestFocus();
  }

  void _sendText(String value) {
    if (!_running) return;
    final ctrl = _ctrl;
    final alt = _alt;
    if (ctrl || alt) _clearModifiers();
    Feel.tick();
    _terminal.textInput(ctrl || alt ? _withModifiers(value, ctrl, alt) : value);
    _focus.requestFocus();
  }

  void _sendControl(String value) {
    if (!_running) return;
    _clearModifiers();
    Feel.tick();
    _pty.write(value);
    _focus.requestFocus();
  }

  void _clearScreen() {
    if (_running) {
      _sendControl('\x0c');
    } else {
      _terminal.write('\x1b[2J\x1b[H');
    }
  }

  void _resetTerminal() {
    _clearModifiers();
    _terminal.write('\x1b' 'c\x1b[2J\x1b[H');
    if (_running) {
      _terminal.write('\r\n');
    }
    _focus.requestFocus();
  }

  Future<void> _copySelection() async {
    final selection = _controller.selection;
    if (selection == null) return;
    final text = _terminal.buffer.getText(selection);
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    _controller.clearSelection();
    _focus.requestFocus();
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _terminal.paste(text);
    _focus.requestFocus();
  }

  void _selectAll() {
    final height = _terminal.buffer.height;
    if (height <= 0) return;
    final top = math.max(0, height - _terminal.viewHeight);
    _controller.setSelection(
      _terminal.buffer.createAnchor(0, top),
      _terminal.buffer.createAnchor(_terminal.viewWidth, height - 1),
      mode: SelectionMode.line,
    );
  }

  Future<void> _handleMenuAction(String? action) async {
    switch (action) {
      case 'copy':
        await _copySelection();
      case 'paste':
        await _pasteClipboard();
      case 'select_all':
        _selectAll();
      case 'clear':
        _clearScreen();
      case 'new_session':
        await _newSession();
      case 'reset':
        _resetTerminal();
      case 'toggle_keys':
        setState(() => _showKeys = !_showKeys);
      case 'restart':
        await _restart();
    }
  }

  List<PopupMenuEntry<String>> _menuItems({bool compact = false}) {
    PopupMenuItem<String> item(String value, String label, {IconData? icon}) => PopupMenuItem<String>(
          value: value,
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: _termMuted),
                const SizedBox(width: 10),
              ],
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 12.5,
                  color: _termFg,
                ),
              ),
            ],
          ),
        );
    final selection = _controller.selection;
    return [
      if (selection != null) item('copy', context.tr('复制'), icon: Icons.copy_rounded),
      item('paste', context.tr('粘贴'), icon: Icons.paste_rounded),
      item('select_all', context.tr('全选'), icon: Icons.select_all_rounded),
      if (!compact) ...[
        const PopupMenuDivider(height: 8),
        item('clear', context.tr('清屏'), icon: Icons.clear_all_rounded),
        item('reset', context.tr('重置终端'), icon: Icons.restart_alt_rounded),
        item('new_session', context.tr('新建会话'), icon: Icons.add_rounded),
        item('restart', context.tr('重新启动 Shell'), icon: Icons.refresh_rounded),
        item(
          'toggle_keys',
          _showKeys ? context.tr('隐藏附加按键') : context.tr('显示附加按键'),
          icon: Icons.keyboard_alt_outlined,
        ),
      ],
    ];
  }

  Future<void> _showTerminalMenu(Offset globalPosition) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      color: const Color(0xFF1C1C1C),
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      items: _menuItems(compact: true),
    );
    await _handleMenuAction(action);
  }

  double _touchDistance() {
    final points = _touchPoints.values.toList(growable: false);
    if (points.length < 2) return 0;
    return (points[0] - points[1]).distance;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_touchPoints.isEmpty) {
      _longPressPointer = event.pointer;
      _longPressDownPosition = event.position;
      _longPressDownAt = DateTime.now();
      _longPressCancelled = false;
    } else if (_touchPoints.isNotEmpty) {
      _longPressCancelled = true;
    }
    _touchPoints[event.pointer] = event.localPosition;
    if (_touchPoints.length == 2) {
      _pinchStartDistance = _touchDistance();
      _pinchStartFontSize = _fontSize;
      _longPressCancelled = true;
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_touchPoints.containsKey(event.pointer)) return;
    _touchPoints[event.pointer] = event.localPosition;
    final down = _longPressDownPosition;
    if (event.pointer == _longPressPointer && down != null && (event.position - down).distance > 14) {
      _longPressCancelled = true;
    }
    if (_touchPoints.length != 2 || _pinchStartDistance <= 0) return;
    final ratio = _touchDistance() / _pinchStartDistance;
    final next = (_pinchStartFontSize * ratio).clamp(8.0, 26.0).toDouble();
    if ((next - _fontSize).abs() >= 0.05) {
      setState(() => _fontSize = next);
    }
  }

  void _onPointerUp(PointerEvent event) {
    final wasLongPress = event.pointer == _longPressPointer &&
        !_longPressCancelled &&
        _longPressDownAt != null &&
        DateTime.now().difference(_longPressDownAt!).inMilliseconds >= 450;
    final globalPosition = event.position;
    _touchPoints.remove(event.pointer);
    if (event.pointer == _longPressPointer) {
      _longPressPointer = null;
      _longPressDownPosition = null;
      _longPressDownAt = null;
      _longPressCancelled = false;
    }
    if (_touchPoints.length < 2) {
      _pinchStartDistance = 0;
    } else if (_touchPoints.length == 2) {
      _pinchStartDistance = _touchDistance();
      _pinchStartFontSize = _fontSize;
    }
    if (wasLongPress) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showTerminalMenu(globalPosition);
      });
    }
  }

  Widget _terminalSurface() {
    if (!_local) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            context.tr('终端仅支持本机 Ubuntu 容器。\n请连接本机容器后使用。'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'JetBrainsMono',
              color: _termMuted,
              fontSize: 12.5,
              height: 1.6,
            ),
          ),
        ),
      );
    }
    if (_loading || _starting) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: _termAccent),
            ),
            const SizedBox(height: 12),
            Text(
              context.tr('正在启动 Shell…'),
              style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12, color: _termMuted),
            ),
          ],
        ),
      );
    }
    if (!_ready || (_error != null && !_running)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error ?? context.tr('本机容器未就绪'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'JetBrainsMono',
                  color: _termFg,
                  fontSize: 12.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 14),
              TextButton(
                onPressed: _ready ? _restart : _boot,
                style: TextButton.styleFrom(foregroundColor: _termAccent),
                child: Text(
                  _ready ? context.tr('重新启动终端') : context.tr('重新检查容器'),
                  style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ColoredBox(
      color: _termBg,
      child: Listener(
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerUp,
        child: TerminalView(
          _terminal,
          controller: _controller,
          focusNode: _focus,
          autofocus: true,
          keyboardType: TextInputType.multiline,
          theme: TerminalThemes.whiteOnBlack,
          textStyle: TerminalStyle(fontSize: _fontSize, height: 1.24, fontFamily: 'JetBrainsMono'),
          backgroundOpacity: 1,
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
          onTapUp: (_, _) => _focus.requestFocus(),
          onSecondaryTapUp: (details, _) => _showTerminalMenu(details.globalPosition),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      height: 38,
      color: _termBg,
      child: Row(
        children: [
          SizedBox(
            width: 38,
            height: 38,
            child: IconButton(
              padding: EdgeInsets.zero,
              iconSize: 20,
              color: _termFg,
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Expanded(
            child: Text(
              _running ? 'bash' : (_local ? 'terminal' : 'terminal (local only)'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'JetBrainsMono',
                fontSize: 12,
                color: _termMuted,
              ),
            ),
          ),
          PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            iconSize: 20,
            color: const Color(0xFF1C1C1C),
            elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            icon: const Icon(Icons.more_vert_rounded, color: _termFg),
            onSelected: _handleMenuAction,
            itemBuilder: (_) => _menuItems(),
          ),
        ],
      ),
    );
  }

  Widget _keyButton({
    String? label,
    IconData? icon,
    VoidCallback? onTap,
    bool active = false,
    double minWidth = 40,
  }) {
    final enabled = onTap != null;
    final color = active ? _termAccent : (enabled ? _termFg : _termDisabled);
    return Material(
      color: active ? const Color(0xFF173322) : _termPanel,
      child: InkWell(
        onTap: onTap,
        splashColor: _termPanelPressed,
        highlightColor: const Color(0xFF222222),
        child: Container(
          height: 37,
          constraints: BoxConstraints(minWidth: minWidth),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          child: icon != null
              ? Icon(icon, size: 18, color: color)
              : Text(
                  label ?? '',
                  style: TextStyle(
                    fontFamily: 'JetBrainsMono',
                    fontSize: 12,
                    height: 1,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _keysBar() {
    final enabled = _running;
    Widget gap() => Container(width: 1, height: 37, color: _termBorder);
    return Container(
      decoration: const BoxDecoration(
        color: _termBg,
        border: Border(top: BorderSide(color: _termBorder, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _keyButton(
                label: 'ESC',
                onTap: enabled ? () => _sendKey(TerminalKey.escape) : null,
              ),
              gap(),
              _keyButton(
                label: 'CTRL',
                active: _ctrl,
                onTap: enabled ? _toggleCtrl : null,
                minWidth: 48,
              ),
              gap(),
              _keyButton(
                label: 'ALT',
                active: _alt,
                onTap: enabled ? _toggleAlt : null,
              ),
              gap(),
              _keyButton(
                label: 'TAB',
                onTap: enabled ? () => _sendKey(TerminalKey.tab) : null,
              ),
              gap(),
              _keyButton(
                label: 'ENTER',
                onTap: enabled ? () => _sendKey(TerminalKey.enter) : null,
                minWidth: 50,
              ),
              gap(),
              _keyButton(
                label: 'HOME',
                onTap: enabled ? () => _sendKey(TerminalKey.home) : null,
                minWidth: 48,
              ),
              gap(),
              _keyButton(
                label: 'END',
                onTap: enabled ? () => _sendKey(TerminalKey.end) : null,
              ),
              gap(),
              _keyButton(
                label: 'PGUP',
                onTap: enabled ? () => _sendKey(TerminalKey.pageUp) : null,
              ),
              gap(),
              _keyButton(
                label: 'PGDN',
                onTap: enabled ? () => _sendKey(TerminalKey.pageDown) : null,
              ),
              gap(),
              _keyButton(
                icon: Icons.arrow_back_rounded,
                onTap: enabled ? () => _sendKey(TerminalKey.arrowLeft) : null,
              ),
              gap(),
              _keyButton(
                icon: Icons.arrow_upward_rounded,
                onTap: enabled ? () => _sendKey(TerminalKey.arrowUp) : null,
              ),
              gap(),
              _keyButton(
                icon: Icons.arrow_downward_rounded,
                onTap: enabled ? () => _sendKey(TerminalKey.arrowDown) : null,
              ),
              gap(),
              _keyButton(
                icon: Icons.arrow_forward_rounded,
                onTap: enabled ? () => _sendKey(TerminalKey.arrowRight) : null,
              ),
              gap(),
              _keyButton(label: '-', onTap: enabled ? () => _sendText('-') : null, minWidth: 36),
              gap(),
              _keyButton(label: '/', onTap: enabled ? () => _sendText('/') : null, minWidth: 36),
              gap(),
              _keyButton(label: '|', onTap: enabled ? () => _sendText('|') : null, minWidth: 36),
              gap(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _exitBanner() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: const BoxDecoration(
        color: Color(0xFF111111),
        border: Border(top: BorderSide(color: _termBorder, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.tx('Shell 已退出（退出码 $_exitCode）', 'Shell exited (code $_exitCode)'),
              style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11.5, color: _termMuted),
            ),
          ),
          TextButton(
            onPressed: _ready ? _newSession : null,
            style: TextButton.styleFrom(foregroundColor: _termAccent),
            child: Text(
              context.tr('新建会话'),
              style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appearanceProvider);
    final showKeys = _showKeys && _local && _ready;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: _termBg,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: _termBg,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: _termBg,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _topBar(),
              Expanded(child: _terminalSurface()),
              if (_exitCode != null && _local) _exitBanner(),
              if (showKeys) _keysBar() else const SizedBox.shrink(),
            ],
          ),
        ),
      ),
    );
  }
}
