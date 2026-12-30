import 'package:xml/xml.dart';

import 'zip_reader.dart';

/// Office XML by local names: producers use different namespace prefixes.
extension OfficeXml on XmlElement {
  String get tag => name.local;

  Iterable<XmlElement> kids(String local) =>
      childElements.where((e) => e.name.local == local);

  XmlElement? kid(String local) {
    for (final e in childElements) {
      if (e.name.local == local) return e;
    }
    return null;
  }

  String? attr(String local) {
    for (final a in attributes) {
      if (a.name.local == local) return a.value;
    }
    return null;
  }

  /// A relationship id (r:id, r:embed): prefixed, unlike a plain `id`.
  String? relation([String local = 'id']) {
    for (final a in attributes) {
      if (a.name.local == local && a.name.prefix != null) return a.value;
    }
    return null;
  }

  /// The [local] elements inside this one, not those nested in another
  /// [local] element (a text box inside a text box is read with its parent).
  Iterable<XmlElement> outer(String local, {String? skipInside}) =>
      descendantElements.where((e) {
        if (e.name.local != local) return false;
        for (final a in e.ancestorElements) {
          if (identical(a, this)) return true;
          if (a.name.local == local || a.name.local == skipInside) {
            return false;
          }
        }
        return true;
      });

  /// The first choice of markup compatibility content, else its fallback.
  XmlElement? get choice => kid('Choice') ?? kid('Fallback');
}

XmlElement parseXml(String text) => XmlDocument.parse(text).rootElement;

/// An on/off property: present means on unless its value says off.
bool isOn(XmlElement? property) {
  if (property == null) return false;
  final value = property.attr('val')?.toLowerCase();
  return value == null || !const {'0', 'false', 'off', 'none'}.contains(value);
}

/// "FF0000" or "FFFF0000" as an opaque ARGB colour; null for auto.
int? hexColor(String? hex) {
  if (hex == null) return null;
  final clean = hex.trim();
  if (clean.length != 6 && clean.length != 8) return null;
  final value = int.tryParse(clean.substring(clean.length - 6), radix: 16);
  return value == null ? null : 0xFF000000 | value;
}

/// The relationships of a part: id → the full name of the target part.
Map<String, String> partRelations(ZipArchive zip, String part) {
  final slash = part.lastIndexOf('/');
  final dir = slash < 0 ? '' : part.substring(0, slash + 1);
  final xml = zip.text('${dir}_rels/${part.substring(slash + 1)}.rels');
  if (xml == null) return const {};
  return {
    for (final r in parseXml(xml).kids('Relationship'))
      if (r.attr('Id') != null && r.attr('TargetMode') != 'External')
        r.attr('Id')!: resolvePart(dir, r.attr('Target') ?? ''),
  };
}

String resolvePart(String dir, String target) {
  if (target.startsWith('/')) return target.substring(1);
  final parts = [...dir.split('/').where((p) => p.isNotEmpty)];
  for (final p in target.split('/')) {
    if (p == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (p != '.' && p.isNotEmpty) {
      parts.add(p);
    }
  }
  return parts.join('/');
}

/// Images Flutter can draw (PNG, JPEG, GIF, BMP, WebP); not EMF/WMF.
bool isShowableImage(List<int> b) =>
    b.length > 12 &&
    ((b[0] == 0x89 && b[1] == 0x50) ||
        (b[0] == 0xFF && b[1] == 0xD8) ||
        (b[0] == 0x47 && b[1] == 0x49) ||
        (b[0] == 0x42 && b[1] == 0x4D) ||
        (b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57 && b[9] == 0x45));
