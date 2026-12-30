import 'dart:convert';
import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:xml/xml.dart';

import 'office_xml.dart';
import 'zip_reader.dart';

/// An Excel file (.xlsx) or a CSV file: its visible sheets as grids, with
/// numbers and dates shown as Excel formats them.
class Workbook {
  const Workbook(this.sheets);

  final List<Sheet> sheets;

  static const maxRows = 5000;
  static const maxColumns = 100;

  /// Throws a [FormatException] when [bytes] are not an Excel file.
  factory Workbook.parse(List<int> bytes) {
    final zip = ZipArchive.read(bytes);
    final xml = zip.text('xl/workbook.xml');
    if (xml == null) throw const FormatException('Not an Excel file');
    final book = parseXml(xml);
    final date1904 = const {
      '1',
      'true',
    }.contains(book.kid('workbookPr')?.attr('date1904'));
    final relations = partRelations(zip, 'xl/workbook.xml');
    final stringsPart = relations.values.firstWhere(
      (p) => p.toLowerCase().endsWith('sharedstrings.xml'),
      orElse: () => 'xl/sharedStrings.xml',
    );
    final stringsXml = zip.text(stringsPart);
    final strings = stringsXml == null
        ? const <String>[]
        : [for (final si in parseXml(stringsXml).kids('si')) richText(si)];
    final styles = _CellStyles.read(zip);
    final sheets = <Sheet>[];
    for (final s in book.kid('sheets')?.kids('sheet') ?? const <XmlElement>[]) {
      if ((s.attr('state') ?? 'visible') != 'visible') continue;
      final part = relations[s.relation()];
      final text = part == null ? null : zip.text(part);
      if (text == null) continue;
      final root = parseXml(text);
      if (root.tag != 'worksheet') continue; // a chart sheet
      sheets.add(
        _readSheet(
          s.attr('name') ?? 'Sheet ${sheets.length + 1}',
          root,
          strings,
          styles,
          date1904,
        ),
      );
    }
    return Workbook(sheets);
  }

  /// A CSV file: comma, semicolon or tab separated, as found on its first line.
  factory Workbook.csv(List<int> bytes, {String name = 'CSV'}) {
    var text = utf8.decode(bytes, allowMalformed: true);
    if (text.startsWith('﻿')) text = text.substring(1);
    final firstLine = text.split('\n').first;
    var delimiter = ',';
    var best = -1;
    for (final d in const [',', ';', '\t', '|']) {
      final count = d.allMatches(firstLine).length;
      if (count > best) {
        best = count;
        delimiter = d;
      }
    }
    final records = parseCsv(text, delimiter);
    final truncated =
        records.length >= maxRows || records.any((r) => r.length > maxColumns);
    final columns = math.min(
      maxColumns,
      records.fold<int>(0, (n, r) => math.max(n, r.length)),
    );
    final number = RegExp(r'^[-+]?[\d,]*\.?\d+%?$');
    final widths = List<double>.filled(columns, 4);
    final rows = <SheetRow>[];
    for (final (index, record) in records.indexed) {
      final cells = <SheetCell?>[
        for (var c = 0; c < columns; c++)
          if (c < record.length && record[c].isNotEmpty)
            SheetCell(
              record[c],
              number: number.hasMatch(record[c].trim()),
              bold: index == 0,
            )
          else
            null,
      ];
      for (var c = 0; c < columns; c++) {
        final length = cells[c]?.text.length ?? 0;
        widths[c] = math.max(widths[c], math.min(40, length + 1));
      }
      rows.add(SheetRow(index + 1, cells));
    }
    return Workbook([
      Sheet(
        name: name,
        rows: rows,
        columnWidths: widths,
        frozenRows: rows.length > 1 ? 1 : 0,
        truncated: truncated,
      ),
    ]);
  }
}

class Sheet {
  const Sheet({
    required this.name,
    required this.rows,
    required this.columnWidths,
    this.rtl = false,
    this.frozenRows = 0,
    this.truncated = false,
  });

  final String name;
  final List<SheetRow> rows;

  /// Excel's column widths, in characters; 0 for a hidden column.
  final List<double> columnWidths;

  /// A right-to-left sheet (Arabic).
  final bool rtl;

  /// Rows kept at the top while scrolling (Excel's frozen panes).
  final int frozenRows;

  /// The sheet has more rows or columns than the app shows.
  final bool truncated;

  int get columnCount => columnWidths.length;

  /// The text of the sheet, tab separated (search, tests).
  String get text => rows
      .map((r) => r.cells.map((c) => c?.text ?? '').join('\t').trimRight())
      .join('\n');
}

class SheetRow {
  const SheetRow(this.number, this.cells);

  /// Its number in Excel, from 1.
  final int number;
  final List<SheetCell?> cells;
}

class SheetCell {
  const SheetCell(
    this.text, {
    this.number = false,
    this.bold = false,
    this.italic = false,
    this.fill,
    this.color,
    this.align,
    this.span = 1,
    this.covered = false,
  });

  final String text;

  /// A number or a date: aligned to the end, like Excel.
  final bool number;
  final bool bold;
  final bool italic;

  /// ARGB colours of the cell and of its text.
  final int? fill;
  final int? color;

  /// Excel's horizontal alignment (left, center, right...).
  final String? align;

  /// Merged cells: the first one spans the columns, the others are covered.
  final int span;
  final bool covered;

  SheetCell merged({String? text, int span = 1, bool covered = false}) =>
      SheetCell(
        text ?? this.text,
        number: number,
        bold: bold,
        italic: italic,
        fill: fill,
        color: color,
        align: align,
        span: span,
        covered: covered,
      );
}

/// "A" for 0, "AB" for 27.
String columnName(int index) {
  var n = index + 1;
  final out = StringBuffer();
  while (n > 0) {
    final rest = (n - 1) % 26;
    out.write(String.fromCharCode(65 + rest));
    n = (n - 1) ~/ 26;
  }
  return out.toString().split('').reversed.join();
}

/// "B12" → (row 11, column 1), from 0.
(int, int) cellPosition(String reference) {
  var column = 0;
  var i = 0;
  final upper = reference.toUpperCase();
  while (i < upper.length) {
    final code = upper.codeUnitAt(i);
    if (code < 65 || code > 90) break;
    column = column * 26 + (code - 64);
    i++;
  }
  final row = int.tryParse(upper.substring(i)) ?? 1;
  return (row - 1, column - 1);
}

/// The text of a shared or inline string: plain, or rich text runs.
String richText(XmlElement item) {
  final plain = item.kid('t');
  final text = plain != null
      ? plain.innerText
      : item.kids('r').map((r) => r.kid('t')?.innerText ?? '').join();
  return text
      .replaceAllMapped(
        RegExp('_x([0-9A-Fa-f]{4})_'),
        (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
      )
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceFirst(RegExp(r'\n+$'), '');
}

Sheet _readSheet(
  String name,
  XmlElement sheet,
  List<String> strings,
  _CellStyles styles,
  bool date1904,
) {
  const yes = {'1', 'true'};
  final view = sheet.kid('sheetViews')?.kid('sheetView');
  final pane = view?.kid('pane');
  final frozenRows = (pane?.attr('state') ?? '').startsWith('frozen')
      ? (double.tryParse(pane?.attr('ySplit') ?? '') ?? 0).round()
      : 0;
  final defaultWidth =
      double.tryParse(
        sheet.kid('sheetFormatPr')?.attr('defaultColWidth') ?? '',
      ) ??
      8.43;
  final widths = <int, double>{};
  for (final col in sheet.kid('cols')?.kids('col') ?? const <XmlElement>[]) {
    final min = int.tryParse(col.attr('min') ?? '') ?? 1;
    final max = int.tryParse(col.attr('max') ?? '') ?? min;
    final width = yes.contains(col.attr('hidden'))
        ? 0.0
        : double.tryParse(col.attr('width') ?? '') ?? defaultWidth;
    for (var c = min; c <= math.min(max, Workbook.maxColumns); c++) {
      widths[c - 1] = width;
    }
  }

  final cells = <int, Map<int, SheetCell>>{};
  final hiddenRows = <int>{};
  var lastRow = -1;
  var lastColumn = -1;
  var truncated = false;
  var rowIndex = -1;
  for (final row
      in sheet.kid('sheetData')?.kids('row') ?? const <XmlElement>[]) {
    rowIndex = (int.tryParse(row.attr('r') ?? '') ?? rowIndex + 2) - 1;
    if (rowIndex >= Workbook.maxRows) {
      truncated = true;
      break;
    }
    if (yes.contains(row.attr('hidden'))) hiddenRows.add(rowIndex);
    var column = -1;
    for (final c in row.kids('c')) {
      final reference = c.attr('r');
      column = reference == null ? column + 1 : cellPosition(reference).$2;
      if (column >= Workbook.maxColumns) {
        truncated = true;
        continue;
      }
      final cell = _readCell(c, strings, styles, date1904);
      if (cell == null) continue;
      (cells[rowIndex] ??= {})[column] = cell;
      if (cell.text.isNotEmpty) {
        lastRow = math.max(lastRow, rowIndex);
        lastColumn = math.max(lastColumn, column);
      }
    }
  }

  final columns = lastColumn + 1;
  final rows = <SheetRow>[];
  final rowAt = <int, int>{};
  for (var r = 0; r <= lastRow; r++) {
    if (hiddenRows.contains(r)) continue;
    rowAt[r] = rows.length;
    rows.add(SheetRow(r + 1, [for (var c = 0; c < columns; c++) cells[r]?[c]]));
  }

  // merged cells: the first spans the range, the others are covered
  for (final merge
      in sheet.kid('mergeCells')?.kids('mergeCell') ?? const <XmlElement>[]) {
    final ends = (merge.attr('ref') ?? '').split(':');
    if (ends.length != 2) continue;
    final (top, left) = cellPosition(ends[0]);
    final (bottom, rightEnd) = cellPosition(ends[1]);
    final right = math.min(rightEnd, columns - 1);
    if (left < 0 || left >= columns || right < left) continue;
    final first = cells[top]?[left] ?? const SheetCell('');
    for (var r = top; r <= math.min(bottom, lastRow); r++) {
      final at = rowAt[r];
      if (at == null) continue;
      final row = rows[at].cells;
      row[left] = first.merged(
        text: r == top ? first.text : '',
        span: right - left + 1,
      );
      for (var c = left + 1; c <= right; c++) {
        row[c] = first.merged(text: '', covered: true);
      }
    }
  }

  final hiddenAbove = hiddenRows.where((r) => r < frozenRows).length;
  return Sheet(
    name: name,
    rows: rows,
    columnWidths: [for (var c = 0; c < columns; c++) widths[c] ?? defaultWidth],
    rtl: yes.contains(view?.attr('rightToLeft')),
    frozenRows: math.max(0, math.min(frozenRows - hiddenAbove, rows.length)),
    truncated: truncated,
  );
}

SheetCell? _readCell(
  XmlElement c,
  List<String> strings,
  _CellStyles styles,
  bool date1904,
) {
  final style = styles.at(int.tryParse(c.attr('s') ?? '') ?? 0);
  final raw = c.kid('v')?.innerText;
  var text = '';
  var number = false;
  switch (c.attr('t') ?? 'n') {
    case 's':
      final index = int.tryParse(raw ?? '') ?? -1;
      text = index >= 0 && index < strings.length ? strings[index] : '';
    case 'inlineStr':
      final inline = c.kid('is');
      text = inline == null ? '' : richText(inline);
    case 'str' || 'e':
      text = raw ?? '';
    case 'b':
      text = raw == '1' ? 'TRUE' : 'FALSE';
    case 'd':
      final date = DateTime.tryParse(raw ?? '');
      text = date == null ? raw ?? '' : _day(date);
      number = date != null;
    default:
      final value = double.tryParse(raw ?? '');
      if (value == null) {
        text = raw ?? '';
      } else {
        text = formatExcelNumber(
          value,
          styles.code(style?.format ?? 0),
          date1904: date1904,
        );
        number = true;
      }
  }
  if (text.isEmpty && style?.fill == null) return null;
  return SheetCell(
    text,
    number: number,
    bold: style?.bold ?? false,
    italic: style?.italic ?? false,
    fill: style?.fill,
    color: style?.color,
    align: style?.align,
  );
}

class _CellStyle {
  const _CellStyle({
    required this.format,
    this.bold = false,
    this.italic = false,
    this.color,
    this.fill,
    this.align,
  });

  final int format;
  final bool bold;
  final bool italic;
  final int? color;
  final int? fill;
  final String? align;
}

class _CellStyles {
  const _CellStyles(this.styles, this.formats);

  final List<_CellStyle> styles;
  final Map<int, String> formats;

  _CellStyle? at(int index) =>
      index >= 0 && index < styles.length ? styles[index] : null;

  String code(int format) => formats[format] ?? _builtInFormats[format] ?? '';

  static _CellStyles read(ZipArchive zip) {
    final xml = zip.text('xl/styles.xml');
    if (xml == null) return const _CellStyles([], {});
    final root = parseXml(xml);
    final theme = _themeColors(zip);
    int? colorOf(XmlElement? e) {
      if (e == null) return null;
      final rgb = hexColor(e.attr('rgb'));
      if (rgb != null) return rgb;
      final index = int.tryParse(e.attr('theme') ?? '');
      if (index == null || index < 0 || index >= theme.length) return null;
      return _tint(theme[index], double.tryParse(e.attr('tint') ?? '') ?? 0);
    }

    final formats = <int, String>{
      for (final f
          in root.kid('numFmts')?.kids('numFmt') ?? const <XmlElement>[])
        if (int.tryParse(f.attr('numFmtId') ?? '') != null)
          int.parse(f.attr('numFmtId')!): f.attr('formatCode') ?? '',
    };
    final fonts = [
      for (final f in root.kid('fonts')?.kids('font') ?? const <XmlElement>[])
        (
          bold: isOn(f.kid('b')),
          italic: isOn(f.kid('i')),
          color: colorOf(f.kid('color')),
        ),
    ];
    final fills = <int?>[
      for (final f in root.kid('fills')?.kids('fill') ?? const <XmlElement>[])
        f.kid('patternFill')?.attr('patternType') == 'solid'
            ? colorOf(f.kid('patternFill')?.kid('fgColor'))
            : null,
    ];
    T? item<T>(List<T> list, String? index) {
      final i = int.tryParse(index ?? '');
      return i == null || i < 0 || i >= list.length ? null : list[i];
    }

    final styles = [
      for (final x in root.kid('cellXfs')?.kids('xf') ?? const <XmlElement>[])
        () {
          final font = item(fonts, x.attr('fontId'));
          final color = font?.color;
          return _CellStyle(
            format: int.tryParse(x.attr('numFmtId') ?? '') ?? 0,
            bold: font?.bold ?? false,
            italic: font?.italic ?? false,
            // black is the default: the app's ink
            color: color == 0xFF000000 ? null : color,
            fill: item<int?>(fills, x.attr('fillId')),
            align: x.kid('alignment')?.attr('horizontal'),
          );
        }(),
    ];
    return _CellStyles(styles, formats);
  }
}

/// The theme colours in Excel's order: light 1, dark 1, light 2, dark 2,
/// then the accents.
List<int> _themeColors(ZipArchive zip) {
  final xml = zip.text('xl/theme/theme1.xml');
  if (xml == null) return const [];
  final scheme = parseXml(xml).outer('clrScheme').firstOrNull;
  if (scheme == null) return const [];
  final colors = [
    for (final c in scheme.childElements)
      hexColor(
            c.kid('srgbClr')?.attr('val') ?? c.kid('sysClr')?.attr('lastClr'),
          ) ??
          0xFF000000,
  ];
  if (colors.length < 4) return colors;
  return [colors[1], colors[0], colors[3], colors[2], ...colors.skip(4)];
}

int _tint(int argb, double tint) {
  if (tint == 0) return argb;
  int channel(int c) =>
      (tint < 0 ? c * (1 + tint) : c + (255 - c) * tint).round().clamp(0, 255);
  return 0xFF000000 |
      (channel((argb >> 16) & 0xFF) << 16) |
      (channel((argb >> 8) & 0xFF) << 8) |
      channel(argb & 0xFF);
}

const _builtInFormats = {
  0: 'General',
  1: '0',
  2: '0.00',
  3: '#,##0',
  4: '#,##0.00',
  9: '0%',
  10: '0.00%',
  11: '0.00E+00',
  12: '# ?/?',
  13: '# ??/??',
  14: 'dd/mm/yyyy',
  15: 'd-mmm-yy',
  16: 'd-mmm',
  17: 'mmm-yy',
  18: 'h:mm AM/PM',
  19: 'h:mm:ss AM/PM',
  20: 'h:mm',
  21: 'h:mm:ss',
  22: 'dd/mm/yyyy h:mm',
  37: '#,##0 ;(#,##0)',
  38: '#,##0 ;[Red](#,##0)',
  39: '#,##0.00;(#,##0.00)',
  40: '#,##0.00;[Red](#,##0.00)',
  45: 'mm:ss',
  46: '[h]:mm:ss',
  47: 'mm:ss.0',
  48: '##0.0E+0',
  49: '@',
};

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

String _day(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

/// A number as an Excel number format shows it: decimals, thousands,
/// percent, currency text, negative in parentheses, dates and times.
String formatExcelNumber(double value, String code, {bool date1904 = false}) {
  final clean = code.trim();
  if (clean.isEmpty || clean.toLowerCase() == 'general' || clean == '@') {
    return generalNumber(value);
  }
  final sections = _sections(clean);
  var section = sections.first;
  var v = value;
  if (value < 0 && sections.length > 1 && sections[1].trim().isNotEmpty) {
    section = sections[1];
    v = -value;
  } else if (value == 0 && sections.length > 2 && sections[2].isNotEmpty) {
    section = sections[2];
  }
  final bare = _bare(section);
  if (RegExp('[dmyhs]', caseSensitive: false).hasMatch(_bare(sections[0]))) {
    return _date(value, _bare(sections[0]).toLowerCase(), date1904);
  }
  if (bare.toLowerCase().contains('general')) {
    return '${_literal(section.split(RegExp('general', caseSensitive: false)).first)}'
            '${generalNumber(v)}'
        .trim();
  }
  if (!RegExp('[0#?]').hasMatch(bare)) return _literal(section).trim();
  if (bare.contains('%')) v *= 100;
  final scale = RegExp(r'[0#?](,+)(?![0#?])').firstMatch(bare)?.group(1);
  if (scale != null) v /= math.pow(1000, scale.length);
  final fraction = RegExp(r'\.([0#?]+)').firstMatch(bare)?.group(1) ?? '';
  final fixed = '0'.allMatches(fraction).length;
  String digits;
  if (RegExp('E[+-]', caseSensitive: false).hasMatch(bare)) {
    digits = v.toStringAsExponential(fraction.length).toUpperCase();
  } else if (v == 0 && !bare.contains('0')) {
    digits = ''; // "#" and "?" show nothing for zero ("-" in accounting)
  } else {
    final grouping = RegExp(r'[0#?],[0#?]').hasMatch(bare);
    final pattern =
        '${grouping ? '#,##0' : '0'}'
        '${fraction.isEmpty ? '' : '.${'0' * fixed}${'#' * (fraction.length - fixed)}'}';
    digits = NumberFormat(pattern, 'en_US').format(v);
  }
  final (first, last) = _digitSpan(section);
  return '${_literal(section.substring(0, first))}$digits'
          '${_literal(section.substring(last + 1))}'
      .trim();
}

/// Where the digits of a format start and end, outside its literal text
/// and its [...] codes ("[$EGP-3801] #,##0.00").
(int, int) _digitSpan(String section) {
  var first = -1;
  var last = -1;
  for (var i = 0; i < section.length; i++) {
    final ch = section[i];
    if (ch == '"' || ch == '[') {
      final end = section.indexOf(ch == '"' ? '"' : ']', i + 1);
      if (end < 0) break;
      i = end;
    } else if (ch == '\\' || ch == '_' || ch == '*') {
      i++;
    } else if ('0#?'.contains(ch)) {
      if (first < 0) first = i;
      last = i;
    }
  }
  return first < 0 ? (0, section.length - 1) : (first, last);
}

/// Excel's "General": integers as they are, else up to 11 digits.
String generalNumber(double value) {
  if (value == value.roundToDouble() && value.abs() < 1e15) {
    return value.toInt().toString();
  }
  final text = value.toStringAsPrecision(11);
  if (text.contains('e') || !text.contains('.')) return text;
  return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// The sections of a format (positive;negative;zero;text).
List<String> _sections(String code) {
  final out = <String>[];
  final current = StringBuffer();
  var quoted = false;
  for (var i = 0; i < code.length; i++) {
    final ch = code[i];
    if (ch == '\\' && i + 1 < code.length) {
      current
        ..write(ch)
        ..write(code[++i]);
      continue;
    }
    if (ch == '"') quoted = !quoted;
    if (ch == ';' && !quoted) {
      out.add(current.toString());
      current.clear();
      continue;
    }
    current.write(ch);
  }
  out.add(current.toString());
  return out;
}

/// A format without its literal text, colours, locales, fills and paddings.
String _bare(String section) => section
    .replaceAll(RegExp(r'"[^"]*"'), '')
    .replaceAll(RegExp(r'\\.'), '')
    .replaceAll(RegExp('[_*].'), '')
    .replaceAll(RegExp(r'\[[^\]]*\]'), '');

/// The literal text of a part of a format: quoted text, escaped characters,
/// currency symbols ([$EGP-...]), with paddings as spaces.
String _literal(String text) {
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (ch == '"') {
      final end = text.indexOf('"', i + 1);
      if (end < 0) break;
      out.write(text.substring(i + 1, end));
      i = end;
    } else if (ch == '\\' && i + 1 < text.length) {
      out.write(text[++i]);
    } else if (ch == '_' && i + 1 < text.length) {
      out.write(' ');
      i++;
    } else if (ch == '*' && i + 1 < text.length) {
      i++;
    } else if (ch == '[') {
      final end = text.indexOf(']', i);
      if (end < 0) break;
      final inner = text.substring(i + 1, end);
      if (inner.startsWith(r'$')) {
        out.write(inner.substring(1).split('-').first);
      }
      i = end;
    } else if (!'#0?,.@'.contains(ch)) {
      out.write(ch);
    }
  }
  return out.toString();
}

String _date(double serial, String bare, bool date1904) {
  final base = date1904 ? DateTime.utc(1904) : DateTime.utc(1899, 12, 30);
  final when = base.add(Duration(milliseconds: (serial * 86400000).round()));
  final hasTime = bare.contains('h') || bare.contains('s');
  final hasDay = bare.contains('d');
  final time = '${_two(when.hour)}:${_two(when.minute)}';
  if (hasTime && !hasDay && !bare.contains('y')) {
    return bare.contains('s') ? '$time:${_two(when.second)}' : time;
  }
  if (!hasDay && bare.contains('y')) {
    return '${_months[when.month - 1]} ${when.year}';
  }
  if (hasDay && !bare.contains('y') && !hasTime) {
    return '${when.day} ${_months[when.month - 1]}';
  }
  return hasTime ? '${_day(when)} $time' : _day(when);
}

/// CSV records (RFC 4180: quoted fields may hold separators and new lines).
List<List<String>> parseCsv(String text, String delimiter) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var started = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(ch);
      }
      continue;
    }
    if (ch == '"' && field.isEmpty) {
      quoted = true;
      started = true;
    } else if (ch == delimiter) {
      row.add(field.toString());
      field.clear();
      started = true;
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
      started = false;
      if (rows.length >= Workbook.maxRows) return rows;
    } else {
      field.write(ch);
      started = true;
    }
  }
  if (started || field.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}
