import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../theme/app_theme.dart';

Future<void> showOcImageViewer(
  BuildContext context, {
  Uint8List? bytes,
  String? url,
  String? label,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.tr('查看图片'),
    barrierColor: Colors.black.withValues(alpha: 0.92),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, _, _) => _ImageViewer(bytes: bytes, url: url, label: label),
    transitionBuilder: (context, animation, _, child) =>
        FadeTransition(opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut), child: child),
  );
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({this.bytes, this.url, this.label});

  final Uint8List? bytes;
  final String? url;
  final String? label;

  Widget? _image() {
    if (bytes != null && bytes!.isNotEmpty) {
      return Image.memory(bytes!, fit: BoxFit.contain, gaplessPlayback: true);
    }
    final raw = url ?? '';
    if (raw.isEmpty) return null;
    if (raw.startsWith('data:')) {
      try {
        final b64 = raw.substring(raw.indexOf(',') + 1);
        final decoded = base64Decode(b64);
        return Image.memory(decoded, fit: BoxFit.contain, gaplessPlayback: true);
      } catch (_) {
        return null;
      }
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return Image.network(
        raw,
        fit: BoxFit.contain,
        loadingBuilder: (context, child, progress) => progress == null
            ? child
            : const SizedBox.square(
                dimension: 34,
                child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white70),
              ),
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 42),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final child = _image();
    final title = label?.trim() ?? '';
    return Material(
      color: Colors.transparent,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).maybePop(),
                child: Center(
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 6,
                    clipBehavior: Clip.none,
                    child: child ??
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.broken_image_outlined, size: 42, color: OcColors.faint),
                            const SizedBox(height: 8),
                            Text(context.tr('图片无法显示'),
                                style: const TextStyle(color: OcColors.faint, fontSize: 13)),
                          ],
                        ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 8,
              top: 8,
              child: Material(
                color: Colors.black.withValues(alpha: 0.35),
                shape: const CircleBorder(),
                child: IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ),
            ),
            if (title.isNotEmpty)
              Positioned(
                left: 60,
                right: 16,
                top: 18,
                child: IgnorePointer(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
