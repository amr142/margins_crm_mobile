import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/files/office_file.dart';
import '../../core/files/presentation.dart';
import '../../core/files/word_document.dart';
import '../../core/files/workbook.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// A Word, Excel, PowerPoint or CSV file shown inside the app. The file is
/// read on the phone: it is not sent to another app or service.
class OfficeFileView extends StatefulWidget {
  const OfficeFileView({
    super.key,
    required this.bytes,
    required this.kind,
    required this.name,
    required this.fallback,
  });

  final List<int> bytes;
  final OfficeKind kind;
  final String name;

  /// Shown when the file cannot be read (damaged, protected...).
  final Widget fallback;

  @override
  State<OfficeFileView> createState() => _OfficeFileViewState();
}

class _OfficeFileViewState extends State<OfficeFileView> {
  static const _zooms = [0.85, 1.0, 1.2, 1.45, 1.75];

  late final Future<Object> _content = _read();
  double _zoom = 1;

  Future<Object> _read() {
    final file = (widget.kind, widget.bytes, widget.name);
    // small files at once, big ones away from the screen's thread
    if (widget.bytes.length < 256 * 1024) {
      return Future(() => readOfficeFile(file));
    }
    return compute(readOfficeFile, file);
  }

  void _zoomBy(int step) {
    final at = _zooms.indexOf(_zoom);
    setState(() {
      _zoom = _zooms[(at + step).clamp(0, _zooms.length - 1)];
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Object>(
      future: _content,
      builder: (context, snapshot) {
        if (snapshot.hasError) return widget.fallback;
        final content = snapshot.data;
        if (content == null) {
          return const Center(
            child: CircularProgressIndicator(color: AppColors.gold),
          );
        }
        final view = switch (content) {
          WordDocument d when d.blocks.isNotEmpty => WordView(
            document: d,
            zoom: _zoom,
          ),
          Workbook w when w.sheets.isNotEmpty => WorkbookView(
            workbook: w,
            zoom: _zoom,
          ),
          Presentation p when p.slides.isNotEmpty => SlidesView(
            presentation: p,
            zoom: _zoom,
          ),
          _ => null,
        };
        if (view == null) {
          return ListView(
            children: [
              EmptyState(
                icon: Icons.description_outlined,
                title: tr('This file is empty'),
              ),
            ],
          );
        }
        return Stack(
          children: [
            Positioned.fill(child: view),
            PositionedDirectional(
              end: 14,
              bottom: 18,
              child: _ZoomButtons(
                onZoomIn: _zoom < _zooms.last ? () => _zoomBy(1) : null,
                onZoomOut: _zoom > _zooms.first ? () => _zoomBy(-1) : null,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ZoomButtons extends StatelessWidget {
  const _ZoomButtons({required this.onZoomIn, required this.onZoomOut});

  final VoidCallback? onZoomIn;
  final VoidCallback? onZoomOut;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 3,
    color: AppColors.surface,
    shape: const StadiumBorder(side: BorderSide(color: AppColors.line)),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: tr('Zoom in'),
          onPressed: onZoomIn,
          icon: const Icon(Icons.zoom_in_rounded),
        ),
        const SizedBox(width: 28, child: Divider(height: 1)),
        IconButton(
          tooltip: tr('Zoom out'),
          onPressed: onZoomOut,
          icon: const Icon(Icons.zoom_out_rounded),
        ),
      ],
    ),
  );
}

/// A colour of the file, unless it would not be seen on white.
Color? _ink(int? argb, {bool onFill = false}) {
  if (argb == null) return null;
  final color = Color(argb);
  if (!onFill && color.computeLuminance() > 0.8) return null;
  return color;
}

// ------------------------------------------------------------------ Word

/// A Word document as a page that flows to the phone's width.
class WordView extends StatelessWidget {
  const WordView({super.key, required this.document, this.zoom = 1});

  final WordDocument document;
  final double zoom;

  /// Without the runs of empty paragraphs Word uses as spacing.
  static List<DocBlock> _compact(List<DocBlock> blocks) {
    final out = <DocBlock>[];
    bool blank(DocBlock b) =>
        b is DocParagraph && b.prefix == null && b.text.trim().isEmpty;
    for (final block in blocks) {
      if (blank(block) && (out.isEmpty || blank(out.last))) continue;
      out.add(block);
    }
    while (out.isNotEmpty && blank(out.last)) {
      out.removeLast();
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _compact(document.blocks);
    // the document's directions, not the app's language: Word's default is
    // left to right, Arabic paragraphs and tables say they are not
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: AppColors.cream,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth - 24 - 40;
            // one sheet of paper, its blocks built as they scroll in
            return SelectionArea(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
                    sliver: DecoratedSliver(
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.line),
                      ),
                      sliver: SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 26),
                        sliver: SliverList.builder(
                          itemCount: blocks.length,
                          itemBuilder: (context, i) => DocBlockView(
                            block: blocks[i],
                            zoom: zoom,
                            width: width,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One block of a Word document: a paragraph, a table or a picture.
class DocBlockView extends StatelessWidget {
  const DocBlockView({
    super.key,
    required this.block,
    required this.zoom,
    required this.width,
    this.inTable = false,
  });

  final DocBlock block;
  final double zoom;

  /// The width it has: pictures and tables fit in it.
  final double width;
  final bool inTable;

  @override
  Widget build(BuildContext context) => switch (block) {
    DocParagraph p => _paragraph(context, p),
    DocTable t => _DocTableView(table: t, zoom: zoom, width: width),
    DocImage image => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Image.memory(
          image.bytes,
          width: math.min(width, (image.width ?? 400) * 1.3 * zoom),
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    ),
  };

  Widget _paragraph(BuildContext context, DocParagraph p) {
    final text = p.text;
    if (text.trim().isEmpty && p.prefix == null) {
      return SizedBox(height: (inTable ? 2 : 10) * zoom);
    }
    final scale = zoom * (inTable ? 0.9 : 1);
    final heading = p.heading > 0;
    final size = switch (p.heading) {
      1 => 22.0,
      2 => 19.0,
      3 => 17.0,
      4 || 5 || 6 => 15.5,
      _ => 14.5,
    };
    final base = heading
        ? AppText.display(size * scale, weight: FontWeight.w600)
        : AppText.body(size * scale, height: 1.45);
    final direction = textDirectionOf(text, p.rtl, Directionality.of(context));
    final body = Text.rich(
      TextSpan(
        children: [
          for (final run in p.runs)
            TextSpan(
              text: run.text.replaceAll('\t', '    '),
              style: base.copyWith(
                fontSize: run.size == null
                    ? null
                    : (run.size! * 1.3).clamp(10.0, 30.0) * scale,
                fontWeight: run.bold ? FontWeight.w700 : null,
                fontStyle: run.italic ? FontStyle.italic : null,
                decoration: TextDecoration.combine([
                  if (run.underline) TextDecoration.underline,
                  if (run.strike) TextDecoration.lineThrough,
                ]),
                color: run.link
                    ? AppColors.blue
                    : _ink(run.color, onFill: inTable),
              ),
            ),
        ],
      ),
      textAlign: switch (p.align) {
        DocAlign.start => TextAlign.start,
        DocAlign.center => TextAlign.center,
        DocAlign.end => TextAlign.end,
        DocAlign.justify => TextAlign.justify,
      },
    );
    final spacing = EdgeInsetsDirectional.only(
      start: p.prefix == null ? 0 : 6.0 + 18 * p.level,
      top: heading ? 12 * zoom : 0,
      bottom: (inTable ? 2 : (p.prefix != null ? 4 : 8)) * zoom,
    );
    return Directionality(
      textDirection: direction,
      child: Padding(
        padding: spacing,
        child: p.prefix == null
            ? body
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: 26 * scale),
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(end: 6 * scale),
                      child: Text(p.prefix!, style: base),
                    ),
                  ),
                  Expanded(child: body),
                ],
              ),
      ),
    );
  }
}

class _DocTableView extends StatelessWidget {
  const _DocTableView({
    required this.table,
    required this.zoom,
    required this.width,
  });

  final DocTable table;
  final double zoom;
  final double width;

  @override
  Widget build(BuildContext context) {
    final count = math.max(
      table.columns.length,
      table.rows.fold<int>(
        0,
        (n, row) => math.max(n, row.fold<int>(0, (m, c) => m + c.span)),
      ),
    );
    if (count == 0) return const SizedBox.shrink();
    final points = [
      for (var i = 0; i < count; i++)
        i < table.columns.length && table.columns[i] > 0
            ? table.columns[i]
            : 72.0,
    ];
    final total = points.fold<double>(0, (a, b) => a + b);
    // inside the table's own border
    final available = width - 1;
    // fit the page when it is not much wider, else scroll sideways
    final fit = total * zoom <= available * 1.6;
    final scale = fit ? available / total : zoom;
    final columns = [
      for (final p in points) math.max(fit ? 36.0 : 56.0, p * scale),
    ];
    const line = BorderSide(color: AppColors.line, width: 0.8);
    final grid = Container(
      decoration: const BoxDecoration(
        border: BorderDirectional(top: line, start: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in table.rows)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: () {
                  final cells = <Widget>[];
                  var at = 0;
                  for (final cell in row) {
                    var cellWidth = 0.0;
                    for (var k = 0; k < cell.span && at + k < count; k++) {
                      cellWidth += columns[at + k];
                    }
                    at += cell.span;
                    if (cellWidth <= 0) continue;
                    cells.add(
                      Container(
                        width: cellWidth,
                        padding: EdgeInsets.all(6 * zoom),
                        decoration: BoxDecoration(
                          color: cell.fill == null ? null : Color(cell.fill!),
                          border: const BorderDirectional(
                            end: line,
                            bottom: line,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final block in cell.blocks)
                              DocBlockView(
                                block: block,
                                zoom: zoom,
                                width: cellWidth - 12 * zoom,
                                inTable: true,
                              ),
                          ],
                        ),
                      ),
                    );
                  }
                  return cells;
                }(),
              ),
            ),
        ],
      ),
    );
    final tableWidth = columns.fold<double>(0, (a, b) => a + b);
    Widget child = Directionality(
      textDirection: table.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: grid,
    );
    if (tableWidth > available + 0.01) {
      child = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: child,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: child,
    );
  }
}

// ----------------------------------------------------------------- Excel

/// An Excel workbook: a tab per sheet, then the sheet as a grid.
class WorkbookView extends StatefulWidget {
  const WorkbookView({super.key, required this.workbook, this.zoom = 1});

  final Workbook workbook;
  final double zoom;

  @override
  State<WorkbookView> createState() => _WorkbookViewState();
}

class _WorkbookViewState extends State<WorkbookView> {
  var _sheet = 0;

  @override
  Widget build(BuildContext context) {
    final sheets = widget.workbook.sheets;
    final sheet = sheets[_sheet.clamp(0, sheets.length - 1)];
    return ColoredBox(
      color: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sheets.length > 1)
            Container(
              height: 52,
              color: AppColors.cream,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                itemCount: sheets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) => Pill(
                  label: sheets[i].name,
                  selected: i == _sheet,
                  onTap: () => setState(() {
                    _sheet = i;
                  }),
                ),
              ),
            ),
          if (sheet.truncated)
            Container(
              color: AppColors.amberSoft,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                tr(
                  'A large sheet: the app shows its first {rows} rows and {columns} columns.',
                  {'rows': Workbook.maxRows, 'columns': Workbook.maxColumns},
                ),
                style: AppText.body(12.5, color: AppColors.amber),
              ),
            ),
          Expanded(
            child: sheet.rows.isEmpty
                ? ListView(
                    children: [
                      EmptyState(
                        icon: Icons.table_chart_outlined,
                        title: tr('This sheet is empty'),
                      ),
                    ],
                  )
                : SheetGrid(
                    key: ValueKey(_sheet),
                    sheet: sheet,
                    zoom: widget.zoom,
                  ),
          ),
        ],
      ),
    );
  }
}

/// A sheet like Excel shows it: column letters, row numbers, frozen rows on
/// top. A tap on a cell shows all its text, to read or copy.
class SheetGrid extends StatefulWidget {
  const SheetGrid({super.key, required this.sheet, this.zoom = 1});

  final Sheet sheet;
  final double zoom;

  @override
  State<SheetGrid> createState() => _SheetGridState();
}

class _SheetGridState extends State<SheetGrid> {
  final _horizontal = ScrollController();

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  double get _zoom => widget.zoom;

  double _columnWidth(double characters) =>
      characters <= 0 ? 0 : (characters * 7.0 + 10).clamp(36.0, 400.0) * _zoom;

  @override
  Widget build(BuildContext context) {
    final sheet = widget.sheet;
    final numberWidth = 44.0 * _zoom;
    final rowHeight = 32.0 * _zoom;
    final frozen = sheet.rows.take(sheet.frozenRows).toList();
    final rest = sheet.rows.skip(sheet.frozenRows).toList();
    return Directionality(
      textDirection: sheet.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final widths = [for (final w in sheet.columnWidths) _columnWidth(w)];
          // empty columns after the last one, like Excel: to the screen's
          // edge, and a few more for long texts to run over
          final empty = _columnWidth(8.43);
          final used = numberWidth + widths.fold<double>(0, (a, b) => a + b);
          var total = used;
          while (total < math.max(constraints.maxWidth, used + 3 * empty)) {
            widths.add(empty);
            total += empty;
          }
          return _grid(
            constraints,
            widths,
            total,
            numberWidth,
            rowHeight,
            frozen,
            rest,
          );
        },
      ),
    );
  }

  Widget _grid(
    BoxConstraints constraints,
    List<double> widths,
    double total,
    double numberWidth,
    double rowHeight,
    List<SheetRow> frozen,
    List<SheetRow> rest,
  ) => Scrollbar(
    controller: _horizontal,
    child: SingleChildScrollView(
      controller: _horizontal,
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: math.max(total, constraints.maxWidth),
        height: constraints.maxHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(widths, numberWidth, rowHeight * 0.8),
            for (final row in frozen)
              _row(row, widths, numberWidth, rowHeight, frozen: true),
            if (frozen.isNotEmpty)
              Container(
                width: total,
                height: 2,
                color: AppColors.gold.withValues(alpha: 0.6),
              ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 110),
                itemExtent: rowHeight,
                itemCount: rest.length,
                itemBuilder: (context, i) =>
                    _row(rest[i], widths, numberWidth, rowHeight),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  static const _line = BorderSide(color: AppColors.line, width: 0.6);

  Widget _header(List<double> widths, double numberWidth, double height) =>
      Container(
        height: height,
        color: AppColors.cream,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: numberWidth),
            for (var c = 0; c < widths.length; c++)
              if (widths[c] > 0)
                Container(
                  width: widths[c],
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    border: BorderDirectional(end: _line, bottom: _line),
                  ),
                  child: Text(
                    columnName(c),
                    style: AppText.body(
                      11.5 * _zoom,
                      color: AppColors.muted,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
          ],
        ),
      );

  Widget _row(
    SheetRow row,
    List<double> widths,
    double numberWidth,
    double height, {
    bool frozen = false,
  }) {
    final cells = <Widget>[
      Container(
        width: numberWidth,
        height: height,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: AppColors.cream,
          border: BorderDirectional(end: _line, bottom: _line),
        ),
        child: Text(
          '${row.number}',
          style: AppText.body(11.5 * _zoom, color: AppColors.muted),
        ),
      ),
    ];
    bool empty(int c) {
      final cell = c < row.cells.length ? row.cells[c] : null;
      return cell == null ||
          (cell.text.isEmpty && cell.fill == null && !cell.covered);
    }

    for (var c = 0; c < widths.length; c++) {
      final cell = c < row.cells.length ? row.cells[c] : null;
      if (cell?.covered ?? false) continue;
      var width = widths[c];
      var last = c;
      for (var k = 1; k < (cell?.span ?? 1) && c + k < widths.length; k++) {
        width += widths[c + k];
        last = c + k;
      }
      // like Excel, a longer text runs over the empty cells after it
      if (cell != null &&
          !cell.number &&
          cell.span == 1 &&
          (cell.align == null ||
              cell.align == 'left' ||
              cell.align == 'general') &&
          cell.text.length * 4 * _zoom > width) {
        final needed = _textWidth(cell.text, _style(cell, frozen)) + 14 * _zoom;
        while (width < needed && last + 1 < widths.length && empty(last + 1)) {
          last++;
          width += widths[last];
        }
      }
      if (width > 0) {
        cells.add(
          _cell(cell, '${columnName(c)}${row.number}', width, height, frozen),
        );
      }
      c = last;
    }
    return SizedBox(
      height: height,
      child: Row(mainAxisSize: MainAxisSize.min, children: cells),
    );
  }

  static double _textWidth(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text.split('\n').first, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  TextStyle _style(SheetCell? cell, bool frozen) =>
      AppText.body(
        13 * _zoom,
        weight: (cell?.bold ?? false) || frozen
            ? FontWeight.w600
            : FontWeight.w400,
        color: _ink(cell?.color, onFill: cell?.fill != null) ?? AppColors.ink,
      ).copyWith(
        fontStyle: (cell?.italic ?? false) ? FontStyle.italic : null,
        fontFeatures: (cell?.number ?? false)
            ? const [FontFeature.tabularFigures()]
            : null,
      );

  Widget _cell(
    SheetCell? cell,
    String reference,
    double width,
    double height,
    bool frozen,
  ) {
    final text = cell?.text ?? '';
    final number = cell?.number ?? false;
    final AlignmentGeometry alignment = switch (cell?.align) {
      'center' || 'centerContinuous' => Alignment.center,
      'right' => Alignment.centerRight,
      'left' => Alignment.centerLeft,
      _ =>
        number
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
    };
    final fill = cell?.fill;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: text.isEmpty ? null : () => _showCell(reference, text),
      child: Container(
        width: width,
        height: height,
        alignment: alignment,
        padding: EdgeInsets.symmetric(horizontal: 6 * _zoom),
        decoration: BoxDecoration(
          color: fill != null
              ? Color(fill)
              : (frozen ? AppColors.goldSoft.withValues(alpha: 0.5) : null),
          border: const BorderDirectional(end: _line, bottom: _line),
        ),
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: _style(cell, frozen),
        ),
      ),
    );
  }

  void _showCell(String reference, String text) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(reference, style: AppText.label()),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.5,
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    text,
                    style: AppText.body(16, height: 1.45),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(tr('Copy')),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  Navigator.of(sheetContext).pop();
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        behavior: SnackBarBehavior.floating,
                        content: Text(
                          tr('{number} copied', {'number': reference}),
                        ),
                      ),
                    );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ PowerPoint

/// A presentation as cards: each slide's title, text and pictures.
class SlidesView extends StatelessWidget {
  const SlidesView({super.key, required this.presentation, this.zoom = 1});

  final Presentation presentation;
  final double zoom;

  @override
  Widget build(BuildContext context) {
    final slides = presentation.slides;
    final fallback = Directionality.of(context);
    return ColoredBox(
      color: AppColors.cream,
      child: SelectionArea(
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
          itemCount: slides.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, i) {
            final slide = slides[i];
            return Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.line),
              ),
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr('Slide {number}', {
                      'number': slide.number,
                    }).toUpperCase(),
                    style: AppText.label(),
                  ),
                  if (slide.title.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      slide.title,
                      textDirection: textDirectionOf(
                        slide.title,
                        null,
                        fallback,
                      ),
                      style: AppText.display(
                        20 * zoom,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                  for (final p in slide.paragraphs)
                    Directionality(
                      textDirection: textDirectionOf(p.text, null, fallback),
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          top: 6,
                          start: 14.0 * p.level,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '•  ',
                              style: AppText.body(
                                14.5 * zoom,
                                color: AppColors.goldDark,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                p.text,
                                style: AppText.body(14.5 * zoom, height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  for (final image in slide.images)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          image,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
