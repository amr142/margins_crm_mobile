import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'inflate_stub.dart' if (dart.library.io) 'inflate_io.dart';

/// A ZIP file: Word, Excel and PowerPoint files are ZIPs of XML parts.
/// Reads the directory once, then each entry when asked.
class ZipArchive {
  ZipArchive._(this._bytes, this._entries);

  final Uint8List _bytes;
  final Map<String, _ZipEntry> _entries;
  late final Map<String, String> _lower = {
    for (final name in _entries.keys) name.toLowerCase(): name,
  };

  /// "PK\x03\x04": the start of every ZIP file.
  static bool looksLikeZip(List<int> bytes) =>
      bytes.length > 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      bytes[2] == 3 &&
      bytes[3] == 4;

  /// Throws a [FormatException] when [data] is not a readable ZIP file.
  factory ZipArchive.read(List<int> data) {
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    if (bytes.length < 22) throw const FormatException('Not a ZIP file');
    final view = ByteData.sublistView(bytes);
    int u16(int at) => view.getUint16(at, Endian.little);
    int u32(int at) => view.getUint32(at, Endian.little);
    // the end of the central directory, before an optional comment
    var end = -1;
    final stop = math.max(0, bytes.length - 22 - 0xFFFF);
    for (var i = bytes.length - 22; i >= stop; i--) {
      if (u32(i) == 0x06054b50) {
        end = i;
        break;
      }
    }
    if (end < 0) throw const FormatException('Not a ZIP file');
    final count = u16(end + 10);
    var at = u32(end + 16);
    if (count == 0xFFFF || at == 0xFFFFFFFF) {
      throw const FormatException('ZIP64 files are not supported');
    }
    final entries = <String, _ZipEntry>{};
    for (var n = 0; n < count; n++) {
      if (at + 46 > bytes.length || u32(at) != 0x02014b50) {
        throw const FormatException('Broken ZIP directory');
      }
      final nameLength = u16(at + 28);
      if (at + 46 + nameLength > bytes.length) {
        throw const FormatException('Broken ZIP directory');
      }
      final name = utf8.decode(
        bytes.sublist(at + 46, at + 46 + nameLength),
        allowMalformed: true,
      );
      entries[name] = _ZipEntry(
        flags: u16(at + 8),
        method: u16(at + 10),
        compressedSize: u32(at + 20),
        size: u32(at + 24),
        localOffset: u32(at + 42),
      );
      at += 46 + nameLength + u16(at + 30) + u16(at + 32);
    }
    return ZipArchive._(bytes, entries);
  }

  Iterable<String> get names => _entries.keys;

  bool contains(String name) => _find(name) != null;

  String? _find(String name) {
    final clean = name.startsWith('/') ? name.substring(1) : name;
    if (_entries.containsKey(clean)) return clean;
    return _lower[clean.toLowerCase()];
  }

  /// The bytes of an entry, or null when there is none.
  Uint8List? file(String name) {
    final key = _find(name);
    if (key == null) return null;
    final entry = _entries[key]!;
    if (entry.flags & 1 != 0) {
      throw const FormatException('The file is password protected');
    }
    final view = ByteData.sublistView(_bytes);
    final at = entry.localOffset;
    if (at + 30 > _bytes.length ||
        view.getUint32(at, Endian.little) != 0x04034b50) {
      throw const FormatException('Broken ZIP entry');
    }
    final start =
        at +
        30 +
        view.getUint16(at + 26, Endian.little) +
        view.getUint16(at + 28, Endian.little);
    final stop = start + entry.compressedSize;
    if (stop > _bytes.length) throw const FormatException('Broken ZIP entry');
    final data = Uint8List.sublistView(_bytes, start, stop);
    return switch (entry.method) {
      0 => data,
      8 => Uint8List.fromList(inflateRaw(data)),
      _ => throw FormatException('Unsupported compression ${entry.method}'),
    };
  }

  /// An entry as text (UTF-8, without a byte order mark).
  String? text(String name) {
    final bytes = file(name);
    if (bytes == null) return null;
    final text = utf8.decode(bytes, allowMalformed: true);
    return text.startsWith('﻿') ? text.substring(1) : text;
  }
}

class _ZipEntry {
  const _ZipEntry({
    required this.flags,
    required this.method,
    required this.compressedSize,
    required this.size,
    required this.localOffset,
  });

  final int flags;
  final int method;
  final int compressedSize;
  final int size;
  final int localOffset;
}

/// Writes a ZIP file without compression (demo files and tests).
List<int> storedZip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final directory = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  for (final entry in files.entries) {
    final name = utf8.encode(entry.key);
    final data = entry.value;
    final crc = _crc32(data);
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20); // version needed
    u16(out, 0x800); // UTF-8 names
    u16(out, 0); // stored
    u16(out, 0); // time
    u16(out, 0x21); // date: 1980-01-01
    u32(out, crc);
    u32(out, data.length);
    u32(out, data.length);
    u16(out, name.length);
    u16(out, 0);
    out
      ..add(name)
      ..add(data);
    u32(directory, 0x02014b50);
    u16(directory, 20); // version made by
    u16(directory, 20);
    u16(directory, 0x800);
    u16(directory, 0);
    u16(directory, 0);
    u16(directory, 0x21);
    u32(directory, crc);
    u32(directory, data.length);
    u32(directory, data.length);
    u16(directory, name.length);
    u16(directory, 0); // extra
    u16(directory, 0); // comment
    u16(directory, 0); // disk
    u16(directory, 0); // internal attributes
    u32(directory, 0); // external attributes
    u32(directory, offset);
    directory.add(name);
  }
  final directoryOffset = out.length;
  final directoryBytes = directory.takeBytes();
  out.add(directoryBytes);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, files.length);
  u16(out, files.length);
  u32(out, directoryBytes.length);
  u32(out, directoryOffset);
  u16(out, 0);
  return out.takeBytes();
}

final List<int> _crcTable = List.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c & 1 != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return crc ^ 0xFFFFFFFF;
}
