import 'dart:convert';

import '../core/files/zip_reader.dart';

/// Office files of the demo (and the tests), written at run time.

const _rels = 'http://schemas.openxmlformats.org/package/2006/relationships';
const _officeRel =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _sheet = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _drawing = 'http://schemas.openxmlformats.org/drawingml/2006/main';

/// A 1×1 PNG.
final demoPixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

List<int> _zip(Map<String, Object> parts) => storedZip({
  for (final e in parts.entries)
    e.key: e.value is String
        ? utf8.encode(e.value as String)
        : e.value as List<int>,
});

String _relations(Map<String, String> targets) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="$_rels">'
    '${targets.entries.map((e) => '<Relationship Id="${e.key}" Type="$_officeRel/x" Target="${e.value}"/>').join()}'
    '</Relationships>';

String _p(String text, {String? style, String? num, bool bidi = false}) =>
    '<w:p><w:pPr>'
    '${style == null ? '' : '<w:pStyle w:val="$style"/>'}'
    '${num == null ? '' : '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="$num"/></w:numPr>'}'
    '${bidi ? '<w:bidi/>' : ''}'
    '</w:pPr><w:r><w:t xml:space="preserve">$text</w:t></w:r></w:p>';

String _cell(String text, {String? fill, bool bold = false}) =>
    '<w:tc><w:tcPr>${fill == null ? '' : '<w:shd w:val="clear" w:fill="$fill"/>'}</w:tcPr>'
    '<w:p><w:r>${bold ? '<w:rPr><w:b/></w:rPr>' : ''}<w:t>$text</w:t></w:r></w:p></w:tc>';

/// "Board memo.docx": a title, headings, lists, a table, Arabic text, a text
/// box; with [withImage], a picture.
List<int> demoWordFile({bool withImage = false}) => _zip({
  '[Content_Types].xml':
      '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="xml" ContentType="application/xml"/></Types>',
  '_rels/.rels': _relations({'rId1': 'word/document.xml'}),
  'word/_rels/document.xml.rels': _relations({
    'rId1': 'styles.xml',
    'rId2': 'numbering.xml',
    'rId3': 'media/image1.png',
  }),
  'word/media/image1.png': demoPixelPng,
  'word/styles.xml':
      '<w:styles xmlns:w="$_w">'
      '<w:docDefaults><w:rPrDefault><w:rPr><w:sz w:val="22"/></w:rPr></w:rPrDefault></w:docDefaults>'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>'
      '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:rPr><w:sz w:val="40"/></w:rPr></w:style>'
      // a localized style id: the name says what it is
      '<w:style w:type="paragraph" w:styleId="1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>'
      '<w:rPr><w:b/><w:color w:val="7A5B12"/><w:sz w:val="28"/></w:rPr></w:style>'
      '</w:styles>',
  'word/numbering.xml':
      '<w:numbering xmlns:w="$_w">'
      '<w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/><w:lvlText w:val=""/></w:lvl></w:abstractNum>'
      '<w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/></w:lvl></w:abstractNum>'
      '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>'
      '<w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num>'
      '</w:numbering>',
  'word/document.xml':
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="$_w" xmlns:r="$_officeRel" xmlns:a="$_drawing" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
      'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" '
      'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" '
      'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape" '
      'xmlns:v="urn:schemas-microsoft-com:vml"><w:body>'
      '${_p('Board memo', style: 'Title')}'
      '<w:p><w:r><w:rPr><w:b/></w:rPr><w:t xml:space="preserve">Subject: </w:t></w:r>'
      '<w:r><w:t>2027 budget of the New Capital tower</w:t></w:r>'
      '<w:del><w:r><w:delText>old wording</w:delText></w:r></w:del>'
      '<w:r><w:rPr><w:vanish/></w:rPr><w:t>hidden text</w:t></w:r></w:p>'
      '<w:p/><w:p/><w:p/>'
      '${_p('Decisions', style: '1')}'
      '${_p('Approve the 2027 budget of EGP 48,500,000.', num: '1')}'
      '${_p('Start the tender for the facade works.', num: '1')}'
      '${_p('Next steps', style: '1')}'
      '${_p('Finance prepares the payment plan.', num: '2')}'
      '${_p('Projects send the schedule by 15 January.', num: '2')}'
      '<w:tbl><w:tblGrid><w:gridCol w:w="3000"/><w:gridCol w:w="2500"/><w:gridCol w:w="2500"/></w:tblGrid>'
      '<w:tr>${_cell('Item', fill: 'C6A45A', bold: true)}${_cell('Owner', fill: 'C6A45A', bold: true)}${_cell('Due', fill: 'C6A45A', bold: true)}</w:tr>'
      '<w:tr>${_cell('Payment plan')}${_cell('Finance')}${_cell('10/01/2027')}</w:tr>'
      '<w:tr>${_cell('Tender file')}${_cell('Projects')}${_cell('15/01/2027')}</w:tr>'
      '</w:tbl>'
      '${_p('تمت الموافقة على الميزانية من لجنة العمليات.', bidi: true)}'
      '<w:p><w:r><mc:AlternateContent><mc:Choice Requires="wps"><w:drawing><wp:anchor>'
      '<wp:extent cx="914400" cy="457200"/><a:graphic><a:graphicData><wps:wsp><wps:txbx><w:txbxContent>'
      '<w:p><w:r><w:t>Signed by the chairman</w:t></w:r></w:p>'
      '</w:txbxContent></wps:txbx></wps:wsp></a:graphicData></a:graphic></wp:anchor></w:drawing></mc:Choice>'
      '<mc:Fallback><w:pict><v:shape><v:textbox><w:txbxContent>'
      '<w:p><w:r><w:t>Signed by the chairman</w:t></w:r></w:p>'
      '</w:txbxContent></v:textbox></v:shape></w:pict></mc:Fallback></mc:AlternateContent></w:r></w:p>'
      '${withImage ? '<w:p><w:r><w:drawing><wp:inline><wp:extent cx="1905000" cy="1905000"/><a:graphic><a:graphicData><pic:pic><pic:blipFill><a:blip r:embed="rId3"/></pic:blipFill></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>' : ''}'
      '</w:body></w:document>',
});

String _c(String ref, {String? s, String? t, String? v, String? inline}) =>
    '<c r="$ref"${s == null ? '' : ' s="$s"'}${t == null ? '' : ' t="$t"'}>'
    '${inline != null
        ? '<is><t>$inline</t></is>'
        : v == null
        ? ''
        : '<v>$v</v>'}</c>';

/// "Budget 2027.xlsx": a budget sheet (frozen header, merged title, number,
/// currency, percent and date formats), an Arabic right-to-left sheet and a
/// hidden one.
List<int> demoWorkbookFile() => _zip({
  '[Content_Types].xml':
      '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="xml" ContentType="application/xml"/></Types>',
  '_rels/.rels': _relations({'rId1': 'xl/workbook.xml'}),
  'xl/workbook.xml':
      '<workbook xmlns="$_sheet" xmlns:r="$_officeRel"><sheets>'
      '<sheet name="Budget" sheetId="1" r:id="rId1"/>'
      '<sheet name="ملاحظات" sheetId="2" r:id="rId2"/>'
      '<sheet name="Hidden" sheetId="3" state="hidden" r:id="rId3"/>'
      '</sheets></workbook>',
  'xl/_rels/workbook.xml.rels': _relations({
    'rId1': 'worksheets/sheet1.xml',
    'rId2': 'worksheets/sheet2.xml',
    'rId3': 'worksheets/sheet3.xml',
    'rId4': 'sharedStrings.xml',
    'rId5': 'styles.xml',
  }),
  'xl/sharedStrings.xml':
      '<sst xmlns="$_sheet">'
      '<si><t>Budget 2027</t></si><si><t>Item</t></si><si><t>Q1</t></si>'
      '<si><t>Q2</t></si><si><t>Total</t></si>'
      '<si><r><t xml:space="preserve">Land </t></r><r><rPr><b/></rPr><t>works</t></r></si>'
      '<si><t>Facade</t></si><si><t>Share of the year</t></si>'
      '<si><t>Approved on</t></si>'
      '</sst>',
  'xl/styles.xml':
      '<styleSheet xmlns="$_sheet">'
      '<numFmts><numFmt numFmtId="164" formatCode="#,##0.00"/>'
      '<numFmt numFmtId="165" formatCode="[\$EGP-3801] #,##0"/></numFmts>'
      '<fonts><font><sz val="11"/></font><font><b/><color rgb="FFFFFFFF"/></font></fonts>'
      '<fills><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF291A16"/></patternFill></fill></fills>'
      '<cellXfs><xf numFmtId="0" fontId="0" fillId="0"/><xf numFmtId="0" fontId="1" fillId="2"/>'
      '<xf numFmtId="164" fontId="0" fillId="0"/><xf numFmtId="10" fontId="0" fillId="0"/>'
      '<xf numFmtId="14" fontId="0" fillId="0"/>'
      '<xf numFmtId="165" fontId="0" fillId="0"><alignment horizontal="center"/></xf></cellXfs>'
      '</styleSheet>',
  'xl/worksheets/sheet1.xml':
      '<worksheet xmlns="$_sheet" xmlns:r="$_officeRel">'
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="2" topLeftCell="A3" state="frozen"/></sheetView></sheetViews>'
      '<cols><col min="1" max="1" width="22" customWidth="1"/><col min="2" max="4" width="15" customWidth="1"/></cols>'
      '<sheetData>'
      '<row r="1">${_c('A1', s: '1', t: 's', v: '0')}${_c('B1', s: '1')}${_c('C1', s: '1')}${_c('D1', s: '1')}</row>'
      '<row r="2">${_c('A2', s: '1', t: 's', v: '1')}${_c('B2', s: '1', t: 's', v: '2')}${_c('C2', s: '1', t: 's', v: '3')}${_c('D2', s: '1', t: 's', v: '4')}</row>'
      '<row r="3">${_c('A3', t: 's', v: '5')}${_c('B3', s: '2', v: '1250000')}${_c('C3', s: '2', v: '980000.5')}<c r="D3" s="2"><f>B3+C3</f><v>2230000.5</v></c></row>'
      '<row r="4">${_c('A4', t: 's', v: '6')}${_c('B4', s: '2', v: '640000')}${_c('C4', s: '2', v: '715250.75')}<c r="D4" s="2"><f>B4+C4</f><v>1355250.75</v></c></row>'
      '<row r="5">${_c('A5', t: 'inlineStr', inline: 'Contingency')}${_c('B5', s: '5', v: '150000')}${_c('D5', s: '2', v: '150000')}</row>'
      '<row r="7">${_c('A7', t: 's', v: '7')}${_c('B7', s: '3', v: '0.125')}${_c('C7', t: 'b', v: '1')}</row>'
      '<row r="8">${_c('A8', t: 's', v: '8')}${_c('B8', s: '4', v: '46402')}</row>'
      '<row r="9" hidden="1">${_c('A9', t: 'str', v: 'hidden row')}</row>'
      '</sheetData>'
      '<mergeCells count="1"><mergeCell ref="A1:D1"/></mergeCells>'
      '</worksheet>',
  'xl/worksheets/sheet2.xml':
      '<worksheet xmlns="$_sheet"><sheetViews><sheetView rightToLeft="1" workbookViewId="0"/></sheetViews>'
      '<sheetData><row r="1">${_c('A1', t: 'inlineStr', inline: 'تمت مراجعة الميزانية')}</row>'
      '<row r="2">${_c('A2', t: 'inlineStr', inline: 'Reviewed by finance_x000D_')}</row></sheetData></worksheet>',
  'xl/worksheets/sheet3.xml':
      '<worksheet xmlns="$_sheet"><sheetData><row r="1">${_c('A1', t: 'inlineStr', inline: 'secret')}</row></sheetData></worksheet>',
});

/// A presentation: a slide with a title, bullets and a picture; a slide
/// with a table.
List<int> demoSlidesFile() {
  const p = 'http://schemas.openxmlformats.org/presentationml/2006/main';
  String shape(String body, {String? placeholder}) =>
      '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Shape"/><p:cNvSpPr/><p:nvPr>'
      '${placeholder == null ? '<p:ph idx="1"/>' : '<p:ph type="$placeholder"/>'}'
      '</p:nvPr></p:nvSpPr><p:txBody>$body</p:txBody></p:sp>';
  return _zip({
    'ppt/presentation.xml':
        '<p:presentation xmlns:p="$p" xmlns:r="$_officeRel"><p:sldIdLst>'
        '<p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId3"/>'
        '</p:sldIdLst></p:presentation>',
    'ppt/_rels/presentation.xml.rels': _relations({
      'rId2': 'slides/slide1.xml',
      'rId3': 'slides/slide2.xml',
    }),
    'ppt/slides/_rels/slide1.xml.rels': _relations({
      'rId2': '../media/image1.png',
    }),
    'ppt/media/image1.png': demoPixelPng,
    'ppt/slides/slide1.xml':
        '<p:sld xmlns:p="$p" xmlns:a="$_drawing" xmlns:r="$_officeRel"><p:cSld><p:spTree>'
        '${shape('<a:p><a:r><a:t>Tower progress</a:t></a:r></a:p>', placeholder: 'title')}'
        '${shape('<a:p><a:r><a:t>Structure 80% done</a:t></a:r></a:p><a:p><a:pPr lvl="1"/><a:r><a:t>Facade starts in March</a:t></a:r></a:p>')}'
        '<p:pic><p:blipFill><a:blip r:embed="rId2"/></p:blipFill></p:pic>'
        '</p:spTree></p:cSld></p:sld>',
    'ppt/slides/slide2.xml':
        '<p:sld xmlns:p="$p" xmlns:a="$_drawing"><p:cSld><p:spTree>'
        '<p:graphicFrame><a:graphic><a:graphicData><a:tbl>'
        '<a:tr><a:tc><a:txBody><a:p><a:r><a:t>Phase</a:t></a:r></a:p></a:txBody></a:tc>'
        '<a:tc><a:txBody><a:p><a:r><a:t>Done</a:t></a:r></a:p></a:txBody></a:tc></a:tr>'
        '<a:tr><a:tc><a:txBody><a:p><a:r><a:t>Structure</a:t></a:r></a:p></a:txBody></a:tc>'
        '<a:tc><a:txBody><a:p><a:r><a:t>80%</a:t></a:r></a:p></a:txBody></a:tc></a:tr>'
        '</a:tbl></a:graphicData></a:graphic></p:graphicFrame>'
        '</p:spTree></p:cSld></p:sld>',
  });
}
