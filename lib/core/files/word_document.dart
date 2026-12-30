import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'office_xml.dart';
import 'zip_reader.dart';

/// A Word file (.docx) as blocks to show on a phone: its text flows to the
/// screen width, like a reading view, with headings, lists, tables, images.
class WordDocument {
  const WordDocument(this.blocks);

  final List<DocBlock> blocks;

  /// Throws a [FormatException] when [bytes] are not a Word file.
  factory WordDocument.parse(List<int> bytes) {
    final zip = ZipArchive.read(bytes);
    final xml = zip.text('word/document.xml');
    if (xml == null) throw const FormatException('Not a Word file');
    final body = parseXml(xml).kid('body');
    if (body == null) return const WordDocument([]);
    return WordDocument(_WordReader(zip).blocks(body));
  }

  /// The text of the document (search, tests).
  String get text => blocks.map(_blockText).join('\n');

  static String _blockText(DocBlock block) => switch (block) {
    DocParagraph p => '${p.prefix == null ? '' : '${p.prefix} '}${p.text}',
    DocTable t =>
      t.rows
          .map(
            (r) => r.map((c) => c.blocks.map(_blockText).join(' ')).join('\t'),
          )
          .join('\n'),
    DocImage _ => '',
  };
}

sealed class DocBlock {
  const DocBlock();
}

enum DocAlign { start, center, end, justify }

class DocParagraph extends DocBlock {
  const DocParagraph({
    required this.runs,
    this.heading = 0,
    this.align = DocAlign.start,
    this.rtl,
    this.prefix,
    this.level = 0,
  });

  final List<DocRun> runs;

  /// 0: body text; 1 to 6: heading levels (1 also for the title).
  final int heading;
  final DocAlign align;

  /// Right to left (Arabic); null: by its first letters.
  final bool? rtl;

  /// The bullet or number of a list item.
  final String? prefix;

  /// The list level, for the indent.
  final int level;

  String get text => runs.map((r) => r.text).join();
}

class DocRun {
  const DocRun(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.size,
    this.color,
    this.link = false,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;

  /// In points, as set in Word.
  final double? size;

  /// ARGB.
  final int? color;
  final bool link;

  bool sameLook(DocRun other) =>
      bold == other.bold &&
      italic == other.italic &&
      underline == other.underline &&
      strike == other.strike &&
      size == other.size &&
      color == other.color &&
      link == other.link;
}

class DocTable extends DocBlock {
  const DocTable(this.rows, {this.columns = const [], this.rtl = false});

  final List<List<DocCell>> rows;

  /// The widths of the grid columns, in points.
  final List<double> columns;
  final bool rtl;
}

class DocCell {
  const DocCell(this.blocks, {this.span = 1, this.fill});

  final List<DocBlock> blocks;

  /// How many grid columns the cell covers.
  final int span;

  /// Its shading (ARGB).
  final int? fill;
}

class DocImage extends DocBlock {
  const DocImage(this.bytes, {this.width});

  final Uint8List bytes;

  /// In points, as placed in Word.
  final double? width;
}

/// Paragraph and character styles: what a style sets, null when it does not.
class _Style {
  const _Style({
    this.basedOn,
    this.heading = 0,
    this.bold,
    this.italic,
    this.underline,
    this.strike,
    this.size,
    this.color,
    this.align,
    this.rtl,
    this.numId,
    this.numLevel,
  });

  final String? basedOn;
  final int heading;
  final bool? bold;
  final bool? italic;
  final bool? underline;
  final bool? strike;
  final double? size;
  final int? color;
  final String? align;
  final bool? rtl;
  final String? numId;
  final int? numLevel;

  /// This style with what [child] sets on top.
  _Style over(_Style child) => _Style(
    heading: child.heading != 0 ? child.heading : heading,
    bold: child.bold ?? bold,
    italic: child.italic ?? italic,
    underline: child.underline ?? underline,
    strike: child.strike ?? strike,
    size: child.size ?? size,
    color: child.color ?? color,
    align: child.align ?? align,
    rtl: child.rtl ?? rtl,
    numId: child.numId ?? numId,
    numLevel: child.numLevel ?? numLevel,
  );

  /// What run properties (rPr) set.
  static _Style ofRun(XmlElement? rPr) {
    bool? toggle(String a, String b) {
      final x = rPr?.kid(a), y = rPr?.kid(b);
      if (x == null && y == null) return null;
      return isOn(x) || isOn(y);
    }

    final underline = rPr?.kid('u');
    final size = double.tryParse(
      rPr?.kid('sz')?.attr('val') ?? rPr?.kid('szCs')?.attr('val') ?? '',
    );
    return _Style(
      bold: toggle('b', 'bCs'),
      italic: toggle('i', 'iCs'),
      underline: underline == null ? null : isOn(underline),
      strike: toggle('strike', 'dstrike'),
      size: size == null ? null : size / 2,
      color: hexColor(rPr?.kid('color')?.attr('val')),
    );
  }
}

class _WordReader {
  _WordReader(this.zip) {
    _readStyles();
    final numbering = zip.text('word/numbering.xml');
    if (numbering != null) _numbering.read(parseXml(numbering));
  }

  final ZipArchive zip;
  late final Map<String, String> _relations = partRelations(
    zip,
    'word/document.xml',
  );
  final _styles = <String, _Style>{};
  final _effectiveStyles = <String, _Style>{};
  final _numbering = _Numbering();
  String? _defaultStyle;
  double? _defaultSize;

  void _readStyles() {
    final xml = zip.text('word/styles.xml');
    if (xml == null) return;
    final root = parseXml(xml);
    _defaultSize = _Style.ofRun(
      root.kid('docDefaults')?.kid('rPrDefault')?.kid('rPr'),
    ).size;
    for (final s in root.kids('style')) {
      final id = s.attr('styleId');
      if (id == null) continue;
      final name = (s.kid('name')?.attr('val') ?? '').toLowerCase();
      final pPr = s.kid('pPr');
      final outline = int.tryParse(pPr?.kid('outlineLvl')?.attr('val') ?? '');
      final heading = name == 'title'
          ? 1
          : name == 'subtitle'
          ? 3
          : int.tryParse(
                  RegExp(r'^heading (\d)$').firstMatch(name)?.group(1) ?? '',
                ) ??
                (outline != null && outline < 6 ? outline + 1 : 0);
      final isDefault = const {'1', 'true'}.contains(s.attr('default'));
      if (s.attr('type') == 'paragraph' && isDefault) _defaultStyle = id;
      final run = _Style.ofRun(s.kid('rPr'));
      final numPr = pPr?.kid('numPr');
      final bidi = pPr?.kid('bidi');
      _styles[id] = _Style(
        basedOn: s.kid('basedOn')?.attr('val'),
        heading: heading.clamp(0, 6),
        bold: run.bold,
        italic: run.italic,
        underline: run.underline,
        strike: run.strike,
        size: run.size,
        color: run.color,
        align: pPr?.kid('jc')?.attr('val'),
        rtl: bidi == null ? null : isOn(bidi),
        numId: numPr?.kid('numId')?.attr('val'),
        numLevel: int.tryParse(numPr?.kid('ilvl')?.attr('val') ?? ''),
      );
    }
  }

  /// A style with all it inherits (basedOn), cached.
  _Style _style(String? id) {
    if (id == null) return const _Style();
    return _effectiveStyles[id] ??= () {
      final chain = <_Style>[];
      var current = _styles[id];
      while (current != null && chain.length < 12) {
        chain.add(current);
        current = current.basedOn == null ? null : _styles[current.basedOn];
      }
      var result = const _Style();
      for (final s in chain.reversed) {
        result = result.over(s);
      }
      return result;
    }();
  }

  List<DocBlock> blocks(XmlElement parent) {
    final out = <DocBlock>[];
    for (final e in parent.childElements) {
      switch (e.tag) {
        case 'p':
          _paragraph(e, out);
        case 'tbl':
          out.add(_table(e));
        case 'sdt':
          final content = e.kid('sdtContent');
          if (content != null) out.addAll(blocks(content));
        case 'customXml' || 'ins' || 'smartTag':
          out.addAll(blocks(e));
        case 'AlternateContent':
          final choice = e.choice;
          if (choice != null) out.addAll(blocks(choice));
      }
    }
    return out;
  }

  void _paragraph(XmlElement p, List<DocBlock> out) {
    final pPr = p.kid('pPr');
    final style = _style(pPr?.kid('pStyle')?.attr('val') ?? _defaultStyle);
    final base = const _Style().over(_Style(size: _defaultSize)).over(style);
    final runs = <DocRun>[];
    final extra = <DocBlock>[];
    _inline(p, base, runs, extra, link: false);
    final numPr = pPr?.kid('numPr');
    final numId = numPr?.kid('numId')?.attr('val') ?? style.numId;
    final level =
        int.tryParse(numPr?.kid('ilvl')?.attr('val') ?? '') ??
        style.numLevel ??
        0;
    final prefix = numId == null || numId == '0'
        ? null
        : _numbering.next(numId, level);
    final bidi = pPr?.kid('bidi');
    final merged = _merge(runs);
    final text = merged.map((r) => r.text).join();
    if (extra.isEmpty || text.trim().isNotEmpty || prefix != null) {
      out.add(
        DocParagraph(
          runs: merged,
          heading: style.heading,
          align: _align(pPr?.kid('jc')?.attr('val') ?? style.align),
          rtl: bidi == null ? style.rtl : isOn(bidi),
          prefix: prefix,
          level: prefix == null ? 0 : level.clamp(0, 8),
        ),
      );
    }
    out.addAll(extra);
  }

  /// Word's left and right are the start and end of the paragraph.
  static DocAlign _align(String? value) => switch (value) {
    'center' => DocAlign.center,
    'right' || 'end' => DocAlign.end,
    'both' || 'distribute' || 'thaiDistribute' => DocAlign.justify,
    _ => DocAlign.start,
  };

  void _inline(
    XmlElement parent,
    _Style style,
    List<DocRun> runs,
    List<DocBlock> extra, {
    required bool link,
  }) {
    for (final e in parent.childElements) {
      switch (e.tag) {
        case 'r':
          _run(e, style, runs, extra, link: link);
        case 'hyperlink':
          _inline(e, style, runs, extra, link: true);
        case 'ins' ||
            'smartTag' ||
            'customXml' ||
            'fldSimple' ||
            'bdo' ||
            'dir' ||
            'moveTo':
          _inline(e, style, runs, extra, link: link);
        case 'sdt':
          final content = e.kid('sdtContent');
          if (content != null) _inline(content, style, runs, extra, link: link);
        case 'AlternateContent':
          final choice = e.choice;
          if (choice != null) _inline(choice, style, runs, extra, link: link);
        // deleted text (del, moveFrom) is not shown
      }
    }
  }

  void _run(
    XmlElement r,
    _Style base,
    List<DocRun> runs,
    List<DocBlock> extra, {
    required bool link,
  }) {
    final rPr = r.kid('rPr');
    if (isOn(rPr?.kid('vanish'))) return; // hidden text
    final style = base
        .over(_style(rPr?.kid('rStyle')?.attr('val')))
        .over(_Style.ofRun(rPr));
    final text = StringBuffer();
    void flush() {
      if (text.isEmpty) return;
      runs.add(
        DocRun(
          text.toString(),
          bold: style.bold ?? false,
          italic: style.italic ?? false,
          underline: (style.underline ?? false) || link,
          strike: style.strike ?? false,
          size: style.size,
          color: style.color == 0xFF000000 ? null : style.color,
          link: link,
        ),
      );
      text.clear();
    }

    for (final e in r.childElements) {
      switch (e.tag) {
        case 't':
          text.write(e.innerText);
        case 'tab' || 'ptab':
          text.write('\t');
        case 'br' || 'cr':
          text.write('\n');
        case 'noBreakHyphen':
          text.write('-');
        case 'drawing' || 'pict' || 'object':
          flush();
          _drawing(e, extra);
        case 'AlternateContent':
          flush();
          final choice = e.choice;
          if (choice != null) _drawing(choice, extra);
      }
    }
    flush();
  }

  /// The pictures and text boxes of a drawing.
  void _drawing(XmlElement drawing, List<DocBlock> extra) {
    for (final box in drawing.outer('txbxContent')) {
      extra.addAll(blocks(box));
    }
    final extent = double.tryParse(
      drawing.outer('extent').firstOrNull?.attr('cx') ?? '',
    );
    final ids = [
      for (final blip in drawing.outer('blip', skipInside: 'txbxContent'))
        ?blip.relation('embed'),
      for (final data in drawing.outer('imagedata', skipInside: 'txbxContent'))
        ?data.relation(),
    ];
    for (final id in ids.toSet()) {
      final target = _relations[id];
      final bytes = target == null ? null : zip.file(target);
      if (bytes == null || !isShowableImage(bytes)) continue;
      extra.add(DocImage(bytes, width: extent == null ? null : extent / 12700));
    }
  }

  DocTable _table(XmlElement table) {
    final columns = [
      for (final c
          in table.kid('tblGrid')?.kids('gridCol') ?? const <XmlElement>[])
        (double.tryParse(c.attr('w') ?? '') ?? 0) / 20,
    ];
    final rows = <List<DocCell>>[];
    for (final row in table.kids('tr')) {
      final cells = <DocCell>[];
      for (final cell in row.kids('tc')) {
        final tcPr = cell.kid('tcPr');
        final merge = tcPr?.kid('vMerge');
        final continued = merge != null && merge.attr('val') != 'restart';
        cells.add(
          DocCell(
            continued ? const [] : blocks(cell),
            span: int.tryParse(tcPr?.kid('gridSpan')?.attr('val') ?? '') ?? 1,
            fill: hexColor(tcPr?.kid('shd')?.attr('fill')),
          ),
        );
      }
      if (cells.isNotEmpty) rows.add(cells);
    }
    return DocTable(
      rows,
      columns: columns,
      rtl: isOn(table.kid('tblPr')?.kid('bidiVisual')),
    );
  }

  /// Runs that look the same, as one.
  static List<DocRun> _merge(List<DocRun> runs) {
    final out = <DocRun>[];
    for (final run in runs) {
      if (out.isNotEmpty && out.last.sameLook(run)) {
        final last = out.removeLast();
        out.add(
          DocRun(
            last.text + run.text,
            bold: run.bold,
            italic: run.italic,
            underline: run.underline,
            strike: run.strike,
            size: run.size,
            color: run.color,
            link: run.link,
          ),
        );
      } else {
        out.add(run);
      }
    }
    return out;
  }
}

/// List numbers, counted like Word: per list, with a restart per instance.
class _Numbering {
  final _abstractOf = <String, String>{};
  final _starts = <String, Map<int, int>>{};
  final _levels =
      <String, Map<int, ({String format, String text, int start})>>{};
  final _counters = <String, List<int?>>{};
  final _used = <String>{};

  void read(XmlElement root) {
    for (final a in root.kids('abstractNum')) {
      final id = a.attr('abstractNumId');
      if (id == null) continue;
      _levels[id] = {
        for (final l in a.kids('lvl'))
          int.tryParse(l.attr('ilvl') ?? '') ?? 0: (
            format: l.kid('numFmt')?.attr('val') ?? 'decimal',
            text: l.kid('lvlText')?.attr('val') ?? '',
            start: int.tryParse(l.kid('start')?.attr('val') ?? '') ?? 1,
          ),
      };
    }
    for (final n in root.kids('num')) {
      final id = n.attr('numId');
      final abstract = n.kid('abstractNumId')?.attr('val');
      if (id == null || abstract == null) continue;
      _abstractOf[id] = abstract;
      _starts[id] = {
        for (final o in n.kids('lvlOverride'))
          if (o.kid('startOverride') != null)
            int.tryParse(o.attr('ilvl') ?? '') ?? 0:
                int.tryParse(o.kid('startOverride')!.attr('val') ?? '') ?? 1,
      };
    }
  }

  String? next(String numId, int level) {
    final abstract = _abstractOf[numId];
    final levels = _levels[abstract];
    if (abstract == null || levels == null) return null;
    final at = level.clamp(0, 8);
    final definition = levels[at] ?? levels[0];
    if (definition == null || definition.format == 'none') return null;
    final counts = _counters.putIfAbsent(
      abstract,
      () => List<int?>.filled(9, null),
    );
    if (_used.add(numId)) {
      for (final entry in (_starts[numId] ?? const <int, int>{}).entries) {
        if (entry.key >= 0 && entry.key < 9) {
          counts[entry.key] = entry.value - 1;
        }
      }
    }
    counts[at] = (counts[at] ?? definition.start - 1) + 1;
    for (var d = at + 1; d < 9; d++) {
      counts[d] = null;
    }
    if (definition.format == 'bullet') return const ['•', '◦', '▪'][at % 3];
    final pattern = definition.text.isEmpty ? '%${at + 1}.' : definition.text;
    return pattern.replaceAllMapped(RegExp(r'%(\d)'), (m) {
      final k = (int.parse(m[1]!) - 1).clamp(0, 8);
      final of = levels[k] ?? definition;
      return listNumber(counts[k] ?? of.start, of.format);
    });
  }
}

/// A list number in one of Word's formats.
String listNumber(int n, String format) {
  if (n < 0) return '$n';
  switch (format) {
    case 'upperLetter' || 'lowerLetter':
      final value = n < 1 ? 1 : n;
      final letter = String.fromCharCode(65 + (value - 1) % 26);
      final text = letter * ((value - 1) ~/ 26 + 1);
      return format == 'lowerLetter' ? text.toLowerCase() : text;
    case 'upperRoman' || 'lowerRoman':
      final text = _roman(n);
      return format == 'lowerRoman' ? text.toLowerCase() : text;
    case 'decimalZero':
      return n < 10 ? '0$n' : '$n';
    case 'arabicAlpha':
      const letters = 'أبتثجحخدذرزسشصضطظعغفقكلمنهوي';
      return letters[(n < 1 ? 0 : n - 1) % letters.length];
    case 'arabicAbjad':
      const letters = 'أبجدهوزحطيكلمنسعفصقرشتثخذضظغ';
      return letters[(n < 1 ? 0 : n - 1) % letters.length];
    case 'hindiNumbers' || 'arabicIndic':
      return '$n'.split('').map((d) => '٠١٢٣٤٥٦٧٨٩'[int.parse(d)]).join();
    default:
      return '$n';
  }
}

String _roman(int n) {
  if (n < 1 || n > 3999) return '$n';
  const values = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
  const symbols = [
    'M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I', //
  ];
  final out = StringBuffer();
  var rest = n;
  for (var i = 0; i < values.length; i++) {
    while (rest >= values[i]) {
      out.write(symbols[i]);
      rest -= values[i];
    }
  }
  return out.toString();
}
