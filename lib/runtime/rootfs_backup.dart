import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class RootfsBackup {
  RootfsBackup(this.root, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Directory root;
  final DateTime Function() _clock;

  static const metaName = '.oc-pocket-backup.json';
  static const format = 'oc-pocket-rootfs';

  static Future<Map<String, Object?>?> readMetadata(File file) async {
    RandomAccessFile? raf;
    try {
      raf = await file.open();
      final header = Uint8List(512);
      var got = 0;
      while (got < header.length) {
        final chunk = await raf.read(header.length - got);
        if (chunk.isEmpty) break;
        header.setRange(got, got + chunk.length, chunk);
        got += chunk.length;
      }
      if (got < header.length) return null;
      final name = String.fromCharCodes(header.sublist(0, 100)).split('\u0000').first;
      if (name != metaName) return null;
      final sizeText = String.fromCharCodes(header.sublist(124, 136)).split('\u0000').first.trim();
      final size = int.tryParse(sizeText, radix: 8);
      if (size == null || size <= 0 || size > 64 * 1024) return null;
      final bytes = Uint8List(size);
      var read = 0;
      while (read < size) {
        final chunk = await raf.read(size - read);
        if (chunk.isEmpty) break;
        bytes.setRange(read, read + chunk.length, chunk);
        read += chunk.length;
      }
      if (read != size) return null;
      final json = jsonDecode(utf8.decode(bytes));
      return json is Map ? json.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    } finally {
      await raf?.close();
    }
  }

  Future<File> create({
    required Directory cache,
    required String runtimeVersion,
    String? opencodeVersion,
    void Function(int done, int total)? onProgress,
  }) async {
    final now = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final file = File('${cache.path}/oc-pocket-linux-$stamp.img');
    final entries = await _walk();
    final total = entries.length + 1;
    final raf = await file.open(mode: FileMode.write);
    var complete = false;
    try {
      onProgress?.call(0, total);
      final meta = utf8.encode(jsonEncode({
        'format': format,
        'version': 1,
        'runtimeVersion': runtimeVersion,
        if (opencodeVersion != null && opencodeVersion.isNotEmpty) 'opencodeVersion': opencodeVersion,
        'createdAt': now.millisecondsSinceEpoch,
      }));
      await _writeHeader(raf, metaName, type: '0', mode: 0x1A4, size: meta.length, mtime: now, link: '');
      await _writeData(raf, meta, meta.length);
      var done = 0;
      for (final entry in entries) {
        await _writeEntry(raf, entry);
        done++;
        if (done % 64 == 0 || done == entries.length) onProgress?.call(done, total);
      }
      await raf.writeFrom(Uint8List(1024));
      onProgress?.call(total, total);
      complete = true;
    } finally {
      await raf.close();
      if (!complete) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
    return file;
  }

  Future<List<_Entry>> _walk() async {
    final out = <_Entry>[];
    Future<void> visit(Directory dir, String prefix) async {
      final children = await dir.list(followLinks: false).toList();
      children.sort((a, b) => a.path.compareTo(b.path));
      for (final child in children) {
        final path = child.path;
        final name = path.substring(path.lastIndexOf('/') + 1);
        if (name.isEmpty) continue;
        final rel = prefix.isEmpty ? name : '$prefix/$name';
        final type = FileSystemEntity.typeSync(path, followLinks: false);
        if (type == FileSystemEntityType.directory) {
          final stat = child.statSync();
          out.add(_Entry.directory('$rel/', stat.modified, stat.mode & 0xFFF));
          await visit(Directory(path), rel);
        } else if (type == FileSystemEntityType.link) {
          try {
            out.add(_Entry.link(rel, _clock(), Link(path).targetSync()));
          } catch (_) {}
        } else if (type == FileSystemEntityType.file) {
          final stat = child.statSync();
          out.add(_Entry.file(rel, stat.modified, stat.mode & 0xFFF, File(path), stat.size));
        }
      }
    }

    await visit(root, '');
    return out;
  }

  Future<void> _writeEntry(RandomAccessFile raf, _Entry entry) async {
    final longName = utf8.encode(entry.name).length > 100;
    final longLink = entry.linkTarget != null && utf8.encode(entry.linkTarget!).length > 100;
    final longSize = entry.size > 0x1FFFFFFFF;
    if (longName || longLink || longSize) {
      final payload = <int>[
        if (longName) ..._paxRecord('path', entry.name),
        if (longLink) ..._paxRecord('linkpath', entry.linkTarget!),
        if (longSize) ..._paxRecord('size', '${entry.size}'),
      ];
      await _writeHeader(raf, 'PaxHeaders.0/pax', type: 'x', mode: 0x1A4, size: payload.length, mtime: entry.modified, link: '');
      await _writeData(raf, payload, payload.length);
    }
    final headerName = longName ? 'pax' : entry.name;
    await _writeHeader(
      raf,
      headerName,
      type: entry.type,
      mode: entry.mode,
      size: longSize ? 0 : entry.size,
      mtime: entry.modified,
      link: longLink ? '' : (entry.linkTarget ?? ''),
    );
    if (entry.file != null) {
      final input = entry.file!.openRead();
      var written = 0;
      await for (final chunk in input) {
        written += chunk.length;
        await raf.writeFrom(chunk);
      }
      if (written != entry.size) {
        throw FileSystemException('file changed while backing up: ${entry.name}');
      }
      final pad = (512 - entry.size % 512) % 512;
      if (pad > 0) await raf.writeFrom(Uint8List(pad));
    }
  }

  Future<void> _writeHeader(
    RandomAccessFile raf,
    String name, {
    required String type,
    required int mode,
    required int size,
    required DateTime mtime,
    required String link,
  }) async {
    final header = Uint8List(512);
    void text(int offset, int length, String value) {
      final bytes = utf8.encode(value);
      final count = bytes.length < length ? bytes.length : length;
      header.setRange(offset, offset + count, bytes.sublist(0, count));
    }

    void octal(int offset, int length, int value) {
      final digits = value.toRadixString(8).padLeft(length - 1, '0');
      final kept = digits.length > length - 1 ? digits.substring(digits.length - (length - 1)) : digits;
      text(offset, length - 1, kept);
      header[offset + length - 1] = 0;
    }

    text(0, 100, name);
    octal(100, 8, mode == 0 ? (type == '5' ? 0x1ED : 0x1A4) : mode);
    octal(108, 8, 0);
    octal(116, 8, 0);
    octal(124, 12, size);
    octal(136, 12, mtime.millisecondsSinceEpoch ~/ 1000);
    header.fillRange(148, 156, 0x20);
    header[156] = type.codeUnitAt(0);
    text(157, 100, link);
    text(257, 6, 'ustar\u0000');
    text(263, 2, '00');
    var sum = 0;
    for (final byte in header) {
      sum += byte;
    }
    final check = sum.toRadixString(8).padLeft(6, '0');
    text(148, 6, check);
    header[154] = 0;
    header[155] = 0x20;
    await raf.writeFrom(header);
  }

  static Future<void> _writeData(RandomAccessFile raf, List<int> data, int size) async {
    await raf.writeFrom(data);
    final pad = (512 - size % 512) % 512;
    if (pad > 0) await raf.writeFrom(Uint8List(pad));
  }

  static List<int> _paxRecord(String key, String value) {
    final body = utf8.encode('$key=$value\n');
    var length = body.length + 1 + 1;
    while (true) {
      final next = body.length + 1 + '$length'.length;
      if (next == length) break;
      length = next;
    }
    return utf8.encode('$length $key=$value\n');
  }
}

class _Entry {
  _Entry.directory(this.name, this.modified, this.mode)
      : type = '5',
        size = 0,
        file = null,
        linkTarget = null;

  _Entry.link(this.name, this.modified, this.linkTarget)
      : type = '2',
        mode = 0x1FF,
        size = 0,
        file = null;

  _Entry.file(this.name, this.modified, this.mode, this.file, this.size)
      : type = '0',
        linkTarget = null;

  final String name;
  final String type;
  final int mode;
  final int size;
  final DateTime modified;
  final File? file;
  final String? linkTarget;
}

class BackupBridge {
  static const _channel = MethodChannel('oc_pocket/backup');
  static const _events = EventChannel('oc_pocket/backup_events');

  static Future<Map<String, String>> paths() async {
    final raw = await _channel.invokeMethod<Map>('paths');
    return (raw ?? const {}).map((key, value) => MapEntry('$key', '$value'));
  }

  static Future<String?> pickImage() => _channel.invokeMethod<String>('pickImage');

  static Future<String?> exportImage(String path, String name) =>
      _channel.invokeMethod<String>('exportImage', {'path': path, 'name': name});

  static Stream<Map<String, dynamic>> events() =>
      _events.receiveBroadcastStream().where((event) => event is Map).map((event) => (event as Map).cast<String, dynamic>());
}
