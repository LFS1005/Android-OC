import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../l10n/app_strings.dart';
import '../runtime/access_bridge.dart';
import '../theme/app_theme.dart';

final RegExp _inlinePattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`)');
Color? _chartPaletteAccent;
List<Color>? _chartPaletteCache;

List<Color> get _chartPalette {
  final accent = OcColors.accent;
  if (_chartPaletteCache != null && _chartPaletteAccent == accent) return _chartPaletteCache!;
  _chartPaletteAccent = accent;
  return _chartPaletteCache = [
    accent,
    OcColors.green,
    OcColors.amber,
    OcColors.red,
    Color(0xFFBEAEDE),
    OcColors.info,
  ];
}

/// Renders markdown text, turning ```dsh-ui JSON blueprints into native cards.
class RichMarkdown extends StatelessWidget {
  const RichMarkdown(this.text, {super.key, this.style, this.streaming = false});

  final String text;
  final TextStyle? style;
  final bool streaming;

  static final _fence = RegExp(r'```[ \t]*(?:dsh-ui|dshui)[ \t]*\r?\n([\s\S]*?)(?:```|$)');

  static String? _sheetLanguage;
  static Color? _sheetAccent;
  static GptMarkdownStyleSheet? _sheetValue;

  static GptMarkdownStyleSheet get _sheet {
    final accent = OcColors.accent;
    if (_sheetValue != null && _sheetLanguage == currentLanguageCode && _sheetAccent == accent) {
      return _sheetValue!;
    }
    _sheetLanguage = currentLanguageCode;
    _sheetAccent = accent;
    _sheetValue = GptMarkdownStyleSheet(
      inlineCode: InlineCodeStyle(
        fontFamily: 'JetBrainsMono',
        color: OcColors.text,
        backgroundColor: Color(0x26FFFFFF),
        borderColor: Color(0x33FFFFFF),
        borderWidth: 0.8,
        borderRadius: Radius.circular(5),
        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      ),
      codeBlock: CodeBlockStyle(
        fontFamily: 'JetBrainsMono',
        textColor: OcColors.text,
        backgroundColor: OcColors.code,
        borderColor: Color(0x1FFFFFFF),
        borderWidth: 0.8,
        borderRadius: Radius.circular(10),
        padding: EdgeInsets.fromLTRB(12, 10, 12, 12),
        headerPadding: EdgeInsets.fromLTRB(8, 6, 6, 0),
        languageStyle: TextStyle(color: OcColors.faint, fontSize: 11),
        showLanguageLabel: true,
        showCopyButton: true,
        copyLabel: trg('复制', 'Copy'),
        copiedLabel: trg('已复制', 'Copied'),
      ),
      heading: const HeadingStyle(
        textStyle: TextStyle(color: OcColors.text, fontWeight: FontWeight.w700, height: 1.35),
        showDivider: false,
      ),
      blockQuote: BlockQuoteStyle(
        barColor: OcColors.accent,
        backgroundColor: Color(0x0FFFFFFF),
        textStyle: TextStyle(color: OcColors.muted),
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        margin: EdgeInsets.symmetric(vertical: 4),
      ),
      list: const ListStyle(
        bulletColor: OcColors.muted,
        markerTextStyle: TextStyle(color: OcColors.text, fontWeight: FontWeight.w600),
      ),
      table: TableStyle(
        borderColor: const Color(0x26FFFFFF),
        borderWidth: 0.8,
        borderRadius: const Radius.circular(8),
        cellPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        headerBackground: const Color(0x14FFFFFF),
        headerTextStyle: const TextStyle(color: OcColors.muted, fontWeight: FontWeight.w700, fontSize: 12.5),
      ),
      link: LinkStyle(color: accent),
      hr: const HrStyle(color: OcColors.rule),
    );
    return _sheetValue!;
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = text.trim();
    if (trimmed.startsWith('{') && trimmed.endsWith('}') && trimmed.contains('"type"')) {
      final card = _tryCard(trimmed);
      if (card != null) return card;
    }
    if (!text.contains('```')) return _markdown(text);
    final matches = _fence.allMatches(text).toList();
    if (matches.isEmpty) return _markdown(text);
    final widgets = <Widget>[];
    var cursor = 0;
    for (final m in matches) {
      final before = text.substring(cursor, m.start).trim();
      if (before.isNotEmpty) widgets.add(_markdown(before));
      final source = m.group(1) ?? '';
      widgets.add(DshUiCard(source: source));
      cursor = m.end;
    }
    final after = text.substring(cursor).trim();
    if (after.isNotEmpty) widgets.add(_markdown(after));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: widgets);
  }

  Widget? _tryCard(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map && _knownType(decoded['type'])) {
        return DshUiCard(source: source);
      }
    } catch (_) {}
    return null;
  }

  static bool _knownType(Object? type) => const {
        'stack',
        'row',
        'text',
        'callout',
        'steps',
        'compare',
        'metric',
        'chart',
        'progress',
        'table',
        'keyValue',
        'list',
      }.contains('$type');

  Widget _markdown(String text) => GptMarkdown(
        text,
        style: style ?? const TextStyle(color: OcColors.text, fontSize: 14.5, height: 1.55),
        styleSheet: _sheet,
        animation: streaming ? GptMarkdownAnimation.fade : GptMarkdownAnimation.none,
        blockAnimation: streaming ? GptMarkdownBlockAnimation.growIn : GptMarkdownBlockAnimation.none,
        isStreaming: streaming,
        charactersPerSecond: 240,
        revealFadeSeconds: 0.3,
        onLinkTap: (url, title) {
          AccessBridge().openUrl(url);
        },
      );
}

class DshUiCard extends StatefulWidget {
  const DshUiCard({super.key, required this.source});

  final String source;

  @override
  State<DshUiCard> createState() => _DshUiCardState();
}

class _DshUiCardState extends State<DshUiCard> {
  String? _builtSource;
  String? _builtStamp;
  Widget? _built;

  @override
  Widget build(BuildContext context) {
    final language = AppLocaleScope.of(context);
    final stamp = '$language|${OcColors.accent.toARGB32()}';
    if (_built == null || _builtSource != widget.source || _builtStamp != stamp) {
      _builtSource = widget.source;
      _builtStamp = stamp;
      _built = _buildCard(widget.source);
    }
    return _built!;
  }

  Widget _buildCard(String source) {
    dynamic decoded;
    try {
      decoded = jsonDecode(source);
    } catch (_) {
      return _fallback(trg('视图数据无法解析', 'Unable to parse view data'), source);
    }
    if (decoded is! Map) {
      return _fallback(trg('视图格式有误', 'Invalid view format'), source);
    }
    final node = decoded.cast<String, dynamic>();
    final title = node['title']?.toString();
    final children = node['children'];
    final Widget body;
    if (node['type'] == null && children is List) {
      body = _renderNode({...node, 'type': 'stack'});
    } else {
      body = _renderNode(node);
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: OcColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: OcColors.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title.trim().isNotEmpty) ...[
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 15, color: OcColors.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: OcColors.text)),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          body,
        ],
      ),
    );
  }

  Widget _fallback(String message, String source) => Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: OcColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: OcColors.border, width: 0.8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.error_outline_rounded, size: 15, color: OcColors.amber),
                const SizedBox(width: 6),
                Text(message, style: const TextStyle(color: OcColors.amber, fontSize: 12.5)),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(
              source.trim().length > 800 ? '${source.trim().substring(0, 800)}…' : source.trim(),
              style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11, color: OcColors.faint, height: 1.4),
            ),
          ],
        ),
      );

  Widget _renderNode(Map<String, dynamic> node) {
    final type = node['type']?.toString() ?? 'stack';
    switch (type) {
      case 'stack':
        return _layout(node, vertical: true);
      case 'row':
        return _layout(node, vertical: false);
      case 'text':
        return _textNode(node);
      case 'callout':
        return _callout(node);
      case 'steps':
        return _steps(node);
      case 'compare':
        return _compare(node);
      case 'metric':
        return _metric(node);
      case 'chart':
        return _chart(node);
      case 'progress':
        return _progress(node);
      case 'table':
        return _table(node);
      case 'keyValue':
        return _keyValue(node);
      case 'list':
        return _list(node);
      case 'options':
        return _options(node);
      case 'confirm':
        return _confirm(node);
      default:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(trg('不支持的视图组件: $type', 'Unsupported view component: $type'),
              style: const TextStyle(color: OcColors.faint, fontSize: 12)),
        );
    }
  }

  Widget _layout(Map<String, dynamic> node, {required bool vertical}) {
    final raw = node['children'];
    final list = raw is List ? raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const <Map<String, dynamic>>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final children = [for (final child in list) _renderNode(child)];
    if (vertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            children[i],
          ],
        ],
      );
    }
    if (children.length == 2) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: children[0]),
          const SizedBox(width: 10),
          Expanded(child: children[1]),
        ],
      );
    }
    return Wrap(spacing: 10, runSpacing: 10, children: [
      for (final child in children)
        ConstrainedBox(constraints: const BoxConstraints(minWidth: 130), child: child),
    ]);
  }

  Widget _textNode(Map<String, dynamic> node) {
    final muted = node['tone'] == 'muted';
    return _inlineText(
      node['text']?.toString() ?? '',
      base: TextStyle(color: muted ? OcColors.muted : OcColors.text, fontSize: 14, height: 1.55),
    );
  }

  Widget _inlineText(String text, {required TextStyle base}) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _inlinePattern.allMatches(text)) {
      if (m.start > cursor) spans.add(TextSpan(text: text.substring(cursor, m.start)));
      final token = m.group(0)!;
      if (token.startsWith('**')) {
        spans.add(TextSpan(text: token.substring(2, token.length - 2), style: const TextStyle(fontWeight: FontWeight.w700)));
      } else {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5, color: OcColors.accent),
        ));
      }
      cursor = m.end;
    }
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(TextSpan(style: base, children: spans));
  }

  Color _toneColor(String? tone, {bool callout = false}) {
    switch (tone) {
      case 'good':
      case 'success':
        return OcColors.green;
      case 'warn':
      case 'warning':
        return OcColors.amber;
      case 'bad':
      case 'danger':
      case 'error':
        return OcColors.red;
      case 'info':
      case 'note':
        return OcColors.info;
      case 'muted':
      case 'secondary':
        return OcColors.faint;
      default:
        return callout ? OcColors.info : OcColors.accent;
    }
  }

  Widget _callout(Map<String, dynamic> node) {
    final color = _toneColor(node['tone']?.toString(), callout: true);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 0.8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: _inlineText(
              node['text']?.toString() ?? '',
              base: const TextStyle(color: OcColors.text, fontSize: 13, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _steps(Map<String, dynamic> node) {
    final raw = node['items'];
    final items = raw is List ? raw : const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          Builder(builder: (_) {
            final item = items[i];
            String label;
            String status;
            String? detail;
            if (item is Map) {
              label = item['label']?.toString() ?? '';
              status = item['status']?.toString() ?? 'todo';
              detail = item['detail']?.toString();
            } else {
              label = '$item';
              status = 'todo';
            }
            final (icon, color) = switch (status) {
              'done' => (Icons.check_circle_rounded, OcColors.green),
              'current' => (Icons.radio_button_checked_rounded, OcColors.accent),
              'failed' => (Icons.cancel_rounded, OcColors.red),
              _ => (Icons.radio_button_unchecked_rounded, OcColors.faint),
            };
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(icon, size: 17, color: color),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            fontWeight: status == 'current' ? FontWeight.w600 : FontWeight.w400,
                            color: status == 'todo' ? OcColors.muted : OcColors.text,
                          )),
                      if (detail != null && detail.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(detail, style: const TextStyle(fontSize: 11.5, color: OcColors.faint, height: 1.4)),
                        ),
                    ],
                  ),
                ),
              ],
            );
          }),
        ],
      ],
    );
  }

  Widget _compare(Map<String, dynamic> node) {
    final raw = node['items'];
    final items = raw is List ? raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const <Map<String, dynamic>>[];
    if (items.isEmpty) return _empty();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Container(
              width: 190,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: OcColors.surfaceHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: OcColors.border, width: 0.8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(items[i]['title']?.toString() ?? '',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      ),
                      if (items[i]['badge'] != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: OcColors.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(items[i]['badge'].toString(),
                              style: TextStyle(fontSize: 10, color: OcColors.accent)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ..._kvRows(items[i]['rows']),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _kvRows(dynamic raw) {
    final rows = <(String, String)>[];
    if (raw is List) {
      for (final row in raw) {
        if (row is List && row.length >= 2) {
          rows.add(('${row[0]}', '${row[1]}'));
        } else if (row is Map) {
          rows.add(('${row['label'] ?? row['name'] ?? ''}', '${row['value'] ?? ''}'));
        }
      }
    } else if (raw is Map) {
      for (final e in raw.entries) {
        rows.add(('${e.key}', '${e.value}'));
      }
    }
    return [
      for (final (k, v) in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(k, style: const TextStyle(fontSize: 12, color: OcColors.faint))),
              const SizedBox(width: 8),
              Flexible(
                child: Text(v,
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: OcColors.text)),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _metric(Map<String, dynamic> node) {
    final tone = node['tone'] == null ? null : _toneColor(node['tone'].toString());
    final trend = node['trend'];
    final trendValues = trend is List ? trend.map((e) => e is num ? e.toDouble() : null).toList() : null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: OcColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: OcColors.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(node['label']?.toString() ?? '',
              style: const TextStyle(fontSize: 11.5, color: OcColors.faint)),
          const SizedBox(height: 4),
          Text(
            node['value']?.toString() ?? '',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: tone ?? OcColors.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (node['caption'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(node['caption'].toString(),
                  style: const TextStyle(fontSize: 11, color: OcColors.faint)),
            ),
          if (trendValues != null && trendValues.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                height: 26,
                width: double.infinity,
                child: CustomPaint(painter: _SparklinePainter(trendValues, tone ?? OcColors.accent)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chart(Map<String, dynamic> node) {
    final kind = node['kind']?.toString() ?? 'bar';
    final categories = (node['categories'] as List? ?? const []).map((e) => '$e').toList();
    final seriesRaw = node['series'] as List? ?? const [];
    final series = <_Series>[];
    for (final s in seriesRaw) {
      if (s is! Map) continue;
      final values = (s['values'] as List? ?? const []).map((e) => e is num ? e.toDouble() : null).toList();
      series.add(_Series(s['name']?.toString(), values));
    }
    if (series.isEmpty || categories.isEmpty) return _empty();
    final unit = node['unit']?.toString() ?? '';
    final caption = node['caption']?.toString();
    final Widget chart;
    switch (kind) {
      case 'donut':
        chart = _DonutChart(categories: categories, values: series.first.values, unit: unit);
      case 'line':
        chart = SizedBox(
          height: 180,
          child: CustomPaint(
            size: const Size(double.infinity, 180),
            painter: _LineChartPainter(categories: categories, series: series, unit: unit),
          ),
        );
      case 'hbar':
        chart = _HBarChart(categories: categories, series: series, unit: unit);
      case 'bar':
      default:
        chart = SizedBox(
          height: 190,
          child: CustomPaint(
            size: const Size(double.infinity, 190),
            painter: _BarChartPainter(categories: categories, series: series, unit: unit),
          ),
        );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        chart,
        if (kind != 'donut' && series.isNotEmpty && (series.length > 1 || (series.first.name?.isNotEmpty ?? false)))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (var i = 0; i < series.length; i++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _chartPalette[i % _chartPalette.length],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(series[i].name?.isNotEmpty == true
                          ? series[i].name!
                          : trg('系列 ${i + 1}', 'Series ${i + 1}'),
                          style: const TextStyle(fontSize: 11, color: OcColors.faint)),
                    ],
                  ),
              ],
            ),
          ),
        if (caption != null && caption.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(caption, style: const TextStyle(fontSize: 11.5, color: OcColors.faint, height: 1.4)),
          ),
      ],
    );
  }

  Widget _progress(Map<String, dynamic> node) {
    final value = (node['value'] as num?)?.toDouble() ?? 0;
    final max = (node['max'] as num?)?.toDouble() ?? 100;
    final ratio = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    final color = _toneColor(node['tone']?.toString());
    final label = node['label']?.toString();
    final caption = node['caption']?.toString() ?? '${(ratio * 100).round()}%';
    if (node['shape'] == 'ring') {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: ratio,
                    strokeWidth: 6,
                    backgroundColor: const Color(0x1FFFFFFF),
                    valueColor: AlwaysStoppedAnimation(color),
                  ),
                ),
                Text(caption, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          if (label != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(label, style: const TextStyle(fontSize: 11.5, color: OcColors.faint)),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, color: OcColors.muted))),
                Text(caption, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: OcColors.text)),
              ],
            ),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 7,
            backgroundColor: const Color(0x1FFFFFFF),
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
        if (label == null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(caption, style: const TextStyle(fontSize: 11, color: OcColors.faint)),
          ),
      ],
    );
  }

  Widget _table(Map<String, dynamic> node) {
    final columns = (node['columns'] as List? ?? const []).map((e) => e is Map ? (e['label']?.toString() ?? '') : '$e').toList();
    final rows = (node['rows'] as List? ?? const []);
    if (columns.isEmpty && rows.isEmpty) return _empty();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 34,
        dataRowMinHeight: 32,
        dataRowMaxHeight: 44,
        columnSpacing: 20,
        horizontalMargin: 4,
        headingRowColor: WidgetStateProperty.all(const Color(0x0AFFFFFF)),
        dividerThickness: 0.6,
        columns: [for (final c in columns) DataColumn(label: Text(c, style: const TextStyle(fontSize: 11.5, color: OcColors.faint, fontWeight: FontWeight.w600)))],
        rows: [
          for (final row in rows)
            if (row is List)
              DataRow(
                cells: [
                  for (var i = 0; i < math.max(columns.length, row.length); i++)
                    DataCell(Text(
                      i < row.length ? '${row[i] ?? ''}' : '',
                      style: const TextStyle(fontSize: 12.5, color: OcColors.text),
                    )),
                ],
              ),
        ],
      ),
    );
  }

  Widget _keyValue(Map<String, dynamic> node) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _kvRows(node['items']),
      );

  Widget _list(Map<String, dynamic> node) {
    final items = node['items'] as List? ?? const [];
    if (items.isEmpty) return _empty();
    return Column(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const Divider(height: 12),
          Builder(builder: (_) {
            final item = items[i];
            if (item is! Map) return Text('$item', style: const TextStyle(fontSize: 13));
            final color = item['tone'] == null ? OcColors.text : _toneColor(item['tone'].toString());
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item['title']?.toString() ?? '',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: color)),
                      if (item['subtitle'] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(item['subtitle'].toString(),
                              style: const TextStyle(fontSize: 11.5, color: OcColors.faint, height: 1.4)),
                        ),
                    ],
                  ),
                ),
                if (item['trailing'] != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text(item['trailing'].toString(),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: OcColors.muted)),
                  ),
              ],
            );
          }),
        ],
      ],
    );
  }

  Widget _options(Map<String, dynamic> node) {
    final options = node['options'] as List? ?? const [];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: OcColors.surfaceHigh,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: OcColors.border, width: 0.8),
            ),
            child: Text(o is Map ? (o['label']?.toString() ?? '') : '$o',
                style: const TextStyle(fontSize: 13, color: OcColors.text)),
          ),
      ],
    );
  }

  Widget _confirm(Map<String, dynamic> node) => Row(
        children: [
          FilledButton(
            onPressed: null,
            child: Text(node['confirmLabel']?.toString() ?? trg('确认', 'Confirm')),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
              onPressed: null,
              child: Text(node['cancelLabel']?.toString() ?? trg('取消', 'Cancel')),
            ),
        ],
      );

  Widget _empty() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(trg('暂无数据', 'No data'), style: const TextStyle(fontSize: 12, color: OcColors.faint)),
      );
}

class _Series {
  _Series(this.name, this.values);
  final String? name;
  final List<double?> values;
}

String _fmtValue(double v, String unit) {
  String s;
  if (v.abs() >= 1000000) {
    s = '${(v / 1000000).toStringAsFixed(v.abs() >= 10000000 ? 0 : 1)}M';
  } else if (v.abs() >= 1000) {
    s = '${(v / 1000).toStringAsFixed(v.abs() >= 10000 ? 0 : 1)}k';
  } else if (v == v.roundToDouble()) {
    s = v.round().toString();
  } else {
    s = v.toStringAsFixed(1);
  }
  return '$s$unit';
}

void _drawGrid(Canvas canvas, Size size, Rect plot, double max, String unit) {
  final paint = Paint()
    ..color = const Color(0x14FFFFFF)
    ..strokeWidth = 0.8;
  for (var i = 0; i <= 3; i++) {
    final y = plot.bottom - plot.height * i / 3;
    canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), paint);
    final value = max * i / 3;
    final tp = TextPainter(
      text: TextSpan(text: _fmtValue(value, unit), style: const TextStyle(fontSize: 9, color: OcColors.faint)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(0, y - tp.height / 2));
  }
}

double _chartMax(List<_Series> series) {
  var max = 0.0;
  for (final s in series) {
    for (final v in s.values) {
      if (v != null && v > max) max = v;
    }
  }
  if (max <= 0) max = 1;
  final exp = math.pow(10, (math.log(max) / math.ln10).floor()).toDouble();
  final norm = max / exp;
  final nice = norm <= 1 ? 1 : (norm <= 2 ? 2 : (norm <= 5 ? 5 : 10));
  return nice * exp;
}

class _BarChartPainter extends CustomPainter {
  _BarChartPainter({required this.categories, required this.series, required this.unit});

  final List<String> categories;
  final List<_Series> series;
  final String unit;

  @override
  void paint(Canvas canvas, Size size) {
    final max = _chartMax(series);
    const left = 38.0;
    final plot = Rect.fromLTRB(left, 8, size.width, size.height - 24);
    _drawGrid(canvas, size, plot, max, unit);
    final groups = categories.length;
    final groupW = plot.width / math.max(groups, 1);
    final seriesN = series.length;
    final barW = math.min(22.0, groupW * 0.62 / math.max(seriesN, 1));
    for (var g = 0; g < groups; g++) {
      final center = plot.left + groupW * (g + 0.5);
      for (var s = 0; s < seriesN; s++) {
        final v = g < series[s].values.length ? series[s].values[g] : null;
        if (v == null) continue;
        final h = (v / max).clamp(0.0, 1.0) * plot.height;
        final x = center - (barW * seriesN) / 2 + s * barW;
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(x + 1, plot.bottom - h, math.max(barW - 2, 2), h),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        );
        canvas.drawRRect(rect, Paint()..color = _chartPalette[s % _chartPalette.length]);
      }
      final step = groups > 10 ? (groups / 8).ceil() : 1;
      if (g % step == 0) {
        final tp = TextPainter(
          text: TextSpan(
            text: categories[g].length > 6 ? '${categories[g].substring(0, 6)}…' : categories[g],
            style: const TextStyle(fontSize: 9.5, color: OcColors.faint),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: groupW * step);
        tp.paint(canvas, Offset(center - tp.width / 2, plot.bottom + 6));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) => true;
}

class _HBarChart extends StatelessWidget {
  const _HBarChart({required this.categories, required this.series, required this.unit});

  final List<String> categories;
  final List<_Series> series;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final max = _chartMax(series);
    return Column(
      children: [
        for (var g = 0; g < categories.length; g++) ...[
          if (g > 0) const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 72,
                child: Text(
                  categories[g],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: OcColors.muted),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var s = 0; s < series.length; s++) ...[
                      if (s > 0) const SizedBox(height: 3),
                      Builder(builder: (_) {
                        final v = g < series[s].values.length ? series[s].values[g] : null;
                        final ratio = v == null ? 0.0 : (v / max).clamp(0.0, 1.0);
                        return Row(
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (_, c) => Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    width: math.max(2, c.maxWidth * ratio),
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: _chartPalette[s % _chartPalette.length],
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 52,
                              child: Text(v == null ? '' : _fmtValue(v, unit),
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(fontSize: 10.5, color: OcColors.faint)),
                            ),
                          ],
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({required this.categories, required this.series, required this.unit});

  final List<String> categories;
  final List<_Series> series;
  final String unit;

  @override
  void paint(Canvas canvas, Size size) {
    final max = _chartMax(series);
    const left = 38.0;
    final plot = Rect.fromLTRB(left, 8, size.width, size.height - 24);
    _drawGrid(canvas, size, plot, max, unit);
    final n = categories.length;
    final step = n <= 1 ? 0.0 : plot.width / (n - 1);
    for (var s = 0; s < series.length; s++) {
      final color = _chartPalette[s % _chartPalette.length];
      final path = Path();
      final dotPaint = Paint()..color = color;
      var started = false;
      for (var i = 0; i < n; i++) {
        final v = i < series[s].values.length ? series[s].values[i] : null;
        if (v == null) {
          started = false;
          continue;
        }
        final x = plot.left + step * i;
        final y = plot.bottom - (v / max).clamp(0.0, 1.0) * plot.height;
        if (!started) {
          path.moveTo(x, y);
          started = true;
        } else {
          path.lineTo(x, y);
        }
        canvas.drawCircle(Offset(x, y), 2.4, dotPaint);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
    final labelStep = n > 10 ? (n / 8).ceil() : 1;
    for (var i = 0; i < n; i += labelStep) {
      final tp = TextPainter(
        text: TextSpan(
          text: categories[i].length > 6 ? '${categories[i].substring(0, 6)}…' : categories[i],
          style: const TextStyle(fontSize: 9.5, color: OcColors.faint),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 60);
      final x = plot.left + step * i;
      tp.paint(canvas, Offset((x - tp.width / 2).clamp(0.0, size.width - tp.width), plot.bottom + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) => true;
}

class _DonutChart extends StatelessWidget {
  const _DonutChart({required this.categories, required this.values, required this.unit});

  final List<String> categories;
  final List<double?> values;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final clean = <(String, double)>[];
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v != null && v > 0) {
        clean.add((i < categories.length ? categories[i] : '${i + 1}', v));
      }
    }
    final total = clean.fold<double>(0, (a, b) => a + b.$2);
    if (total <= 0) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Text(trg('暂无数据', 'No data'), style: const TextStyle(fontSize: 12, color: OcColors.faint)),
      );
    }
    return Row(
      children: [
        SizedBox(
          width: 132,
          height: 132,
          child: CustomPaint(painter: _DonutPainter(clean, total)),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < clean.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _chartPalette[i % _chartPalette.length],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(clean[i].$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
                      ),
                      Text('${(clean[i].$2 / total * 100).toStringAsFixed(0)}% · ${_fmtValue(clean[i].$2, unit)}',
                          style: const TextStyle(fontSize: 11, color: OcColors.faint)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.items, this.total);

  final List<(String, double)> items;
  final double total;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 18.0;
    final rect = Offset(stroke / 2, stroke / 2) & Size(size.width - stroke, size.height - stroke);
    var start = -math.pi / 2;
    const gap = 0.03;
    for (var i = 0; i < items.length; i++) {
      final sweep = items[i].$2 / total * math.pi * 2;
      final paint = Paint()
        ..color = _chartPalette[i % _chartPalette.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      if (items.length > 1) {
        canvas.drawArc(rect, start + gap / 2, math.max(sweep - gap, 0.01), false, paint);
      } else {
        canvas.drawArc(rect, start, sweep, false, paint);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => true;
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(this.values, this.color);

  final List<double?> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final nums = values.whereType<double>().toList();
    if (nums.length < 2) return;
    final minV = nums.reduce(math.min);
    final maxV = nums.reduce(math.max);
    final range = (maxV - minV) == 0 ? 1.0 : (maxV - minV);
    final step = size.width / math.max(values.length - 1, 1);
    final path = Path();
    var started = false;
    Offset? last;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        started = false;
        continue;
      }
      final x = step * i;
      final y = size.height - 3 - (v - minV) / range * (size.height - 6);
      if (!started) {
        path.moveTo(x, y);
        started = true;
      } else {
        path.lineTo(x, y);
      }
      last = Offset(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (last != null) canvas.drawCircle(last, 2.6, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) => true;
}
