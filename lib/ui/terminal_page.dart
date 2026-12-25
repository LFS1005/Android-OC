import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xterm/xterm.dart';

import '../feel/feel.dart';
import '../l10n/app_strings.dart';
import '../runtime/local_pty.dart';
import '../runtime/local_runtime.dart';
import '../state/appearance_state.dart';
import '../state/event_hub.dart';
import '../theme/app_theme.dart';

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
  double _fontSize = 13;
  final Map<int, Offset> _touchPoints = {};
  double _pinchStartDistance = 0;
  double _pinchStartFontSize = 13;
  String? _error;
  int? _exitCode;

  @override
  void initState() {
    super.initState();
    final api = ref.read(apiProvider);
    final host = api?.base.host ?? '';
    _local = host == '127.0.0.1' || host == 'localhost' || host == '::1';
    _decoder = const Utf8Decoder(allowMalformed: true)
        .startChunkedConversion(_TextSink((text) => _terminal.write(text)));
    _terminal.onOutput = (data) {
      if (!_running) return;
      _pty.write(data.replaceAll('\r\n', '\r').replaceAll('\n', '\r'));
    };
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
      if (!ready) error = trg('本机容器未启动：请先在首页启动本机容器', 'Local container is not running; start it on the home screen first');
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
    });
    final cols = _terminal.viewWidth > 0 ? _terminal.viewWidth : 80;
    final rows = _terminal.viewHeight > 0 ? _terminal.viewHeight : 24;
    final ok = await _pty.start(cols: cols, rows: rows, cwd: '/root');
    if (!mounted) return;
    setState(() {
      _starting = false;
      if (!ok) {
        _running = false;
        _error = trg('终端启动失败，请确认本机容器正在运行', 'Terminal failed to start; confirm the local container is running');
      }
    });
  }

  Future<void> _restart() async {
    Feel.tap();
    await _pty.stop();
    _terminal.write('\r\n');
    await _startShell();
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
            _error = trg('${event['message'] ?? '终端发生错误'}', '${event['message'] ?? 'Terminal error'}');
          });
        }
      case 'exit':
        if (mounted) {
          setState(() {
            _running = false;
            _exitCode = event['code'] is int ? event['code'] as int : -1;
          });
        }
    }
  }

  double _touchDistance() {
    final points = _touchPoints.values.toList(growable: false);
    if (points.length < 2) return 0;
    return (points[0] - points[1]).distance;
  }

  void _onPointerDown(PointerDownEvent event) {
    _touchPoints[event.pointer] = event.localPosition;
    if (_touchPoints.length == 2) {
      _pinchStartDistance = _touchDistance();
      _pinchStartFontSize = _fontSize;
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_touchPoints.containsKey(event.pointer)) return;
    _touchPoints[event.pointer] = event.localPosition;
    if (_touchPoints.length != 2 || _pinchStartDistance <= 0) return;
    final ratio = _touchDistance() / _pinchStartDistance;
    final next = (_pinchStartFontSize * ratio).clamp(8.0, 26.0).toDouble();
    if ((next - _fontSize).abs() >= 0.05) {
      setState(() => _fontSize = next);
    }
  }

  void _onPointerEnd(PointerEvent event) {
    _touchPoints.remove(event.pointer);
    if (_touchPoints.length < 2) {
      _pinchStartDistance = 0;
    } else if (_touchPoints.length == 2) {
      _pinchStartDistance = _touchDistance();
      _pinchStartFontSize = _fontSize;
    }
  }

  void _sendRaw(String data) {
    if (!_running) return;
    Feel.tick();
    _pty.write(data);
    _focus.requestFocus();
  }

  BoxDecoration _glass({double radius = 22}) => BoxDecoration(
        color: OcColors.chrome,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: OcColors.hairline, width: 0.8),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6)),
        ],
      );

  Widget _terminalSurface() {
    if (!_local) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            context.tr('终端仅支持本机 Ubuntu 容器。\n请连接本机容器后使用。'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: OcColors.muted, fontSize: 13, height: 1.6),
          ),
        ),
      );
    }
    if (_loading || _starting) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (!_ready || (_error != null && !_running)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.terminal_rounded, size: 34, color: OcColors.faint),
              const SizedBox(height: 12),
              Text(
                _error ?? context.tr('本机容器未就绪'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: OcColors.muted, fontSize: 13, height: 1.55),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _ready ? _restart : _boot,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(_ready ? context.tr('重新启动终端') : context.tr('重新检查容器')),
              ),
            ],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: ColoredBox(
        color: const Color(0xFF080B12),
        child: Listener(
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerEnd,
          onPointerCancel: _onPointerEnd,
          child: TerminalView(
            _terminal,
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            keyboardType: TextInputType.multiline,
            theme: TerminalThemes.defaultTheme,
            textStyle: TerminalStyle(fontSize: _fontSize, height: 1.28, fontFamily: 'JetBrainsMono'),
            backgroundOpacity: 0,
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 10),
            onTapUp: (_, _) => _focus.requestFocus(),
          ),
        ),
      ),
    );
  }

  Widget _key(String label, String data, {IconData? icon}) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _running ? () => _sendRaw(data) : null,
            child: Container(
              height: 36,
              constraints: const BoxConstraints(minWidth: 42),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              child: icon != null
                  ? Icon(icon, size: 17, color: _running ? OcColors.text : OcColors.ghost)
                  : Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _running ? OcColors.text : OcColors.ghost,
                      ),
                    ),
            ),
          ),
        ),
      );

  Widget _keysBar() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            _key('ESC', '\x1b'),
            _key('ENTER', '\r'),
            _key('TAB', '\t'),
            _key('CTRL-C', '\x03'),
            _key('CTRL-D', '\x04'),
            _key('', '\x1b[D', icon: Icons.arrow_back_rounded),
            _key('', '\x1b[A', icon: Icons.arrow_upward_rounded),
            _key('', '\x1b[B', icon: Icons.arrow_downward_rounded),
            _key('', '\x1b[C', icon: Icons.arrow_forward_rounded),
            _key('|', '|'),
            _key('~', '~'),
            _key('/', '/'),
            _key('-', '-'),
            const SizedBox(width: 4),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    ref.watch(appearanceProvider);
    final statusColor = _running
        ? OcColors.green
        : (_starting || _loading ? OcColors.amber : (_ready ? OcColors.faint : OcColors.red));
    final subtitle = !_local
        ? context.tr('仅支持本机容器')
        : !_ready || _error != null
            ? context.tr('本机 Ubuntu 容器 · 未连接')
            : _running
                ? context.tx(
                    '交互式 Shell · ${_terminal.viewWidth}×${_terminal.viewHeight} · /root',
                    'Interactive shell · ${_terminal.viewWidth}×${_terminal.viewHeight} · /root',
                  )
                : (_starting ? context.tr('正在启动 Shell…') : context.tr('Shell 已结束'));
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: OcBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: Row(
                  children: [
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => Navigator.of(context).maybePop(),
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: _glass(),
                          child: const Icon(Icons.arrow_back_rounded, size: 21, color: OcColors.text),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 52,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: _glass(radius: 26),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.tr('终端'),
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.25, color: OcColors.text)),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                                ),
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
                    const SizedBox(width: 8),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _running ? () => _sendRaw('\x0c') : null,
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: _glass(),
                          child: Icon(Icons.cleaning_services_rounded, size: 19, color: _running ? OcColors.text : OcColors.ghost),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                  decoration: BoxDecoration(
                    color: const Color(0xF20A0E16),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: OcColors.hairline, width: 0.8),
                  ),
                  child: _terminalSurface(),
                ),
              ),
              if (_exitCode != null && _local) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                    decoration: _glass(radius: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.tx('Shell 已退出（退出码 $_exitCode）', 'Shell exited (code $_exitCode)'),
                            style: const TextStyle(fontSize: 12, color: OcColors.muted),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _ready ? _restart : null,
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: Text(context.tr('新建终端')),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_local && _ready) ...[
                _keysBar(),
                const SizedBox(height: 6),
              ],
              SizedBox(height: MediaQuery.of(context).padding.bottom > 0 ? 2 : 8),
            ],
          ),
        ),
      ),
    );
  }
}
