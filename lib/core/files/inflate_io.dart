import 'dart:io';

/// Raw DEFLATE data (no zlib header), as stored in ZIP files.
List<int> inflateRaw(List<int> data) => ZLibDecoder(raw: true).convert(data);
