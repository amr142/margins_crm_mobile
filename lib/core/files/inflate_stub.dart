/// Without dart:io (web) compressed ZIP entries cannot be read.
List<int> inflateRaw(List<int> data) =>
    throw UnsupportedError('Compressed files cannot be opened here.');
