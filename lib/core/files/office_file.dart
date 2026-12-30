import 'presentation.dart';
import 'word_document.dart';
import 'workbook.dart';
import 'zip_reader.dart';

/// The Office files the app shows itself.
enum OfficeKind { word, excel, powerpoint, csv }

/// Which Office file [bytes] hold: by their content (a .docx, .xlsx or
/// .pptx is a ZIP of known parts), or a CSV by its name or type.
OfficeKind? officeKindOf(
  List<int> bytes, {
  String name = '',
  String contentType = '',
}) {
  if (ZipArchive.looksLikeZip(bytes)) {
    try {
      final zip = ZipArchive.read(bytes);
      if (zip.contains('word/document.xml')) return OfficeKind.word;
      if (zip.contains('xl/workbook.xml')) return OfficeKind.excel;
      if (zip.contains('ppt/presentation.xml')) return OfficeKind.powerpoint;
    } on FormatException {
      return null;
    }
    return null;
  }
  final lower = name.toLowerCase();
  final type = contentType.toLowerCase();
  if (lower.endsWith('.csv') || type.contains('csv')) return OfficeKind.csv;
  return null;
}

/// Reads an Office file into what the viewer shows: a [WordDocument], a
/// [Workbook] or a [Presentation]. A top-level function, for `compute`.
Object readOfficeFile((OfficeKind, List<int>, String) file) {
  final (kind, bytes, name) = file;
  return switch (kind) {
    OfficeKind.word => WordDocument.parse(bytes),
    OfficeKind.excel => Workbook.parse(bytes),
    OfficeKind.powerpoint => Presentation.parse(bytes),
    OfficeKind.csv => Workbook.csv(bytes, name: name),
  };
}
