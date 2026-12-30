import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'office_xml.dart';
import 'zip_reader.dart';

/// A PowerPoint file (.pptx): each slide's title, text and pictures.
class Presentation {
  const Presentation(this.slides);

  final List<Slide> slides;

  /// Throws a [FormatException] when [bytes] are not a PowerPoint file.
  factory Presentation.parse(List<int> bytes) {
    final zip = ZipArchive.read(bytes);
    final xml = zip.text('ppt/presentation.xml');
    if (xml == null) throw const FormatException('Not a PowerPoint file');
    final relations = partRelations(zip, 'ppt/presentation.xml');
    final slides = <Slide>[];
    for (final id
        in parseXml(xml).kid('sldIdLst')?.kids('sldId') ??
            const <XmlElement>[]) {
      final part = relations[id.relation()];
      final text = part == null ? null : zip.text(part);
      if (part == null || text == null) continue;
      slides.add(
        _SlideReader(zip, part).read(parseXml(text), slides.length + 1),
      );
    }
    return Presentation(slides);
  }

  String get text => slides
      .map((s) => [s.title, ...s.paragraphs.map((p) => p.text)].join('\n'))
      .join('\n\n');
}

class Slide {
  const Slide({
    required this.number,
    this.title = '',
    this.paragraphs = const [],
    this.images = const [],
  });

  final int number;
  final String title;
  final List<SlideText> paragraphs;
  final List<Uint8List> images;
}

class SlideText {
  const SlideText(this.text, {this.level = 0});

  final String text;

  /// The bullet level, from 0.
  final int level;
}

class _SlideReader {
  _SlideReader(this.zip, String part) : relations = partRelations(zip, part);

  final ZipArchive zip;
  final Map<String, String> relations;
  var _title = '';
  final _paragraphs = <SlideText>[];
  final _images = <Uint8List>[];

  Slide read(XmlElement root, int number) {
    final tree = root.kid('cSld')?.kid('spTree');
    if (tree != null) _walk(tree);
    return Slide(
      number: number,
      title: _title,
      paragraphs: _paragraphs,
      images: _images,
    );
  }

  void _walk(XmlElement parent) {
    for (final e in parent.childElements) {
      switch (e.tag) {
        case 'sp':
          final placeholder = e
              .kid('nvSpPr')
              ?.kid('nvPr')
              ?.kid('ph')
              ?.attr('type');
          final texts = [
            for (final p in e.kid('txBody')?.kids('p') ?? const <XmlElement>[])
              SlideText(
                _text(p),
                level: int.tryParse(p.kid('pPr')?.attr('lvl') ?? '') ?? 0,
              ),
          ].where((t) => t.text.trim().isNotEmpty).toList();
          if ((placeholder == 'title' || placeholder == 'ctrTitle') &&
              _title.isEmpty) {
            _title = texts.map((t) => t.text).join(' ');
          } else {
            _paragraphs.addAll(texts);
          }
        case 'pic':
          final id = e.outer('blip').firstOrNull?.relation('embed');
          final part = relations[id];
          final bytes = part == null ? null : zip.file(part);
          if (bytes != null && isShowableImage(bytes)) _images.add(bytes);
        case 'graphicFrame':
          for (final row in e.outer('tr')) {
            final cells = [
              for (final cell in row.kids('tc'))
                [for (final p in cell.outer('p')) _text(p)]
                    .where((t) => t.trim().isNotEmpty)
                    .join(' '),
            ].where((t) => t.isNotEmpty);
            if (cells.isNotEmpty) _paragraphs.add(SlideText(cells.join(' · ')));
          }
        case 'grpSp':
          _walk(e);
        case 'AlternateContent':
          final choice = e.choice;
          if (choice != null) _walk(choice);
      }
    }
  }

  static String _text(XmlElement paragraph) {
    final out = StringBuffer();
    for (final e in paragraph.childElements) {
      switch (e.tag) {
        case 'r' || 'fld':
          out.write(e.kid('t')?.innerText ?? '');
        case 'br':
          out.write('\n');
      }
    }
    return out.toString();
  }
}
