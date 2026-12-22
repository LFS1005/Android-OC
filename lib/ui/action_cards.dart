import 'package:flutter/material.dart';

import '../api/models.dart';
import '../l10n/app_strings.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

class PermissionCard extends StatelessWidget {
  const PermissionCard({super.key, required this.permission, required this.onReply});

  final OcPermission permission;
  final ValueChanged<String> onReply;

  @override
  Widget build(BuildContext context) {
    final meta = permission.metadata;
    final detail = (meta['command'] ?? meta['path'] ?? meta['url'] ?? '').toString();
    return LiquidGlass(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      borderRadius: 24,
      blur: 18,
      tint: OcColors.amber,
      backgroundColor: const Color(0xF2292309),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.shield_outlined, size: 17, color: OcColors.amber),
              const SizedBox(width: 8),
              Text(context.tr('权限请求'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: OcColors.amber)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(permission.permission,
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 11.5, color: OcColors.muted)),
              ),
            ],
          ),
          if (permission.patterns.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(permission.patterns.join(' · '),
                style: const TextStyle(fontSize: 11.5, color: OcColors.text)),
          ],
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(color: OcColors.code, borderRadius: BorderRadius.circular(8)),
              child: Text(detail,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: OcColors.muted)),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 38), textStyle: const TextStyle(fontSize: 13)),
                  onPressed: () => onReply('once'),
                  child: Text(context.tr('允许一次')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), textStyle: const TextStyle(fontSize: 13)),
                  onPressed: () => onReply('always'),
                  child: Text(context.tr('始终允许')),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 38,
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: OcColors.red),
                  onPressed: () => onReply('reject'),
                  child: Text(context.tr('拒绝'), style: const TextStyle(fontSize: 13)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class QuestionCard extends StatefulWidget {
  const QuestionCard({super.key, required this.request, required this.onAnswer, required this.onReject});

  final OcQuestionRequest request;
  final ValueChanged<List<List<String>>> onAnswer;
  final VoidCallback onReject;

  @override
  State<QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<QuestionCard> {
  late final List<Set<String>> _selected;
  late final List<TextEditingController> _custom;

  @override
  void initState() {
    super.initState();
    _selected = List.generate(widget.request.questions.length, (_) => <String>{});
    _custom = List.generate(widget.request.questions.length, (_) => TextEditingController());
  }

  @override
  void dispose() {
    for (final c in _custom) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle(int index, String label, bool multiple) {
    final set = _selected[index];
    setState(() {
      if (multiple) {
        if (!set.add(label)) set.remove(label);
      } else {
        if (set.contains(label)) {
          set.clear();
        } else {
          set
            ..clear()
            ..add(label);
        }
      }
    });
  }

  void _submit() {
    final answers = <List<String>>[];
    for (var i = 0; i < widget.request.questions.length; i++) {
      final labels = [..._selected[i]];
      final custom = _custom[i].text.trim();
      if (custom.isNotEmpty) labels.add(custom);
      answers.add(labels);
    }
    widget.onAnswer(answers);
  }

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      borderRadius: 24,
      tint: OcColors.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.help_outline_rounded, size: 17, color: OcColors.accent),
              SizedBox(width: 8),
              Text(context.tr('需要你的回答'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: OcColors.accent)),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < widget.request.questions.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == widget.request.questions.length - 1 ? 4 : 14),
              child: _question(i),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 38), textStyle: const TextStyle(fontSize: 13)),
                  onPressed: _submit,
                  child: Text(context.tr('提交回答')),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 38,
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: OcColors.muted),
                  onPressed: widget.onReject,
                  child: Text(context.tr('跳过'), style: const TextStyle(fontSize: 13)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _question(int index) {
    final q = widget.request.questions[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (q.header.isNotEmpty)
          Text(q.header,
              style: const TextStyle(fontSize: 11, color: OcColors.muted, fontWeight: FontWeight.w600)),
        if (q.header.isNotEmpty) const SizedBox(height: 3),
        Text(q.question, style: const TextStyle(fontSize: 13, color: OcColors.text, height: 1.4)),
        if (q.options.isNotEmpty) const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in q.options)
              q.multiple
                  ? FilterChip(
                      label: Text(option.label, style: const TextStyle(fontSize: 12)),
                      selected: _selected[index].contains(option.label),
                      onSelected: (_) => _toggle(index, option.label, true),
                      backgroundColor: OcColors.surfaceHigh,
                      selectedColor: OcColors.accent.withValues(alpha: 0.22),
                      checkmarkColor: OcColors.accent,
                      side: const BorderSide(color: OcColors.border),
                    )
                  : ChoiceChip(
                      label: Text(option.label, style: const TextStyle(fontSize: 12)),
                      selected: _selected[index].contains(option.label),
                      onSelected: (_) => _toggle(index, option.label, false),
                      backgroundColor: OcColors.surfaceHigh,
                      selectedColor: OcColors.accent.withValues(alpha: 0.22),
                      checkmarkColor: OcColors.accent,
                      side: const BorderSide(color: OcColors.border),
                    ),
          ],
        ),
        if (q.custom) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _custom[index],
            style: const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(
              hintText: context.tr('自定义回答…'),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ),
        ],
      ],
    );
  }
}
