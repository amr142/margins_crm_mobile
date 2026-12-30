import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../core/files/office_file.dart';
import '../../core/odoo/odoo_client.dart';
import '../../data/form_values.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'office_viewer.dart';

/// The icon of a file by its name or type.
IconData fileIcon(String name, [String? mimetype]) {
  final lower = '${mimetype ?? ''} ${name.toLowerCase()}';
  if (lower.contains('pdf')) return Icons.picture_as_pdf_outlined;
  if (RegExp(r'image|\.png|\.jpe?g|\.gif|\.webp|\.heic').hasMatch(lower)) {
    return Icons.image_outlined;
  }
  if (RegExp(r'sheet|excel|\.xlsx?|\.csv').hasMatch(lower)) {
    return Icons.table_chart_outlined;
  }
  if (RegExp(r'word|\.docx?|\.odt').hasMatch(lower)) {
    return Icons.description_outlined;
  }
  if (RegExp(r'presentation|powerpoint|\.pptx?').hasMatch(lower)) {
    return Icons.slideshow_outlined;
  }
  return Icons.insert_drive_file_outlined;
}

/// Opens an attachment in the app (PDF, image, Word, Excel, PowerPoint,
/// CSV, text), never in the browser.
Future<void> openAttachment(BuildContext context, Attachment file) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AttachmentViewerScreen(file: file)),
    );

/// Several files: the list, each one opens in the app.
class AttachmentsScreen extends StatelessWidget {
  const AttachmentsScreen({super.key, required this.files, this.title});

  final List<Attachment> files;
  final String? title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title ?? tr('Documents & attachments'))),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [FilesList(files: files)],
    ),
  );
}

/// A file of Odoo shown inside the app.
class AttachmentViewerScreen extends StatefulWidget {
  const AttachmentViewerScreen({super.key, required this.file});

  final Attachment file;

  @override
  State<AttachmentViewerScreen> createState() => _AttachmentViewerScreenState();
}

class _AttachmentViewerScreenState extends State<AttachmentViewerScreen> {
  late final Future<OdooFile> _file = backendOf(context)
      .attachmentFile(widget.file.id);

  String _name(OdooFile file) =>
      (file.name?.isNotEmpty ?? false) ? file.name! : widget.file.name;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.file.name, overflow: TextOverflow.ellipsis),
        actions: [
          FutureBuilder<OdooFile>(
            future: _file,
            builder: (context, snapshot) => snapshot.data == null
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: tr('Share'),
                    icon: const Icon(Icons.ios_share_rounded),
                    onPressed: () => Printing.sharePdf(
                      bytes: Uint8List.fromList(snapshot.data!.bytes),
                      filename: _name(snapshot.data!),
                    ),
                  ),
          ),
        ],
      ),
      body: AsyncBody<OdooFile>(
        future: _file,
        builder: (context, file) {
          final bytes = Uint8List.fromList(file.bytes);
          if (file.isPdf) {
            return PdfPreview(
              build: (_) async => bytes,
              canChangeOrientation: false,
              canChangePageFormat: false,
              canDebug: false,
              allowSharing: true,
              allowPrinting: true,
              pdfFileName: _name(file),
              loadingWidget: const CircularProgressIndicator(
                color: AppColors.gold,
              ),
            );
          }
          if (file.isImage) {
            return Container(
              color: Colors.black,
              alignment: Alignment.center,
              child: InteractiveViewer(
                maxScale: 6,
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      _Unsupported(file: file, name: _name(file)),
                ),
              ),
            );
          }
          final kind = officeKindOf(
            file.bytes,
            name: _name(file),
            contentType: file.contentType,
          );
          if (kind != null) {
            return OfficeFileView(
              bytes: file.bytes,
              kind: kind,
              name: _name(file),
              fallback: _Unsupported(
                file: file,
                name: _name(file),
                message: tr(
                  'This file could not be read in the app. Share it to open it in another app.',
                ),
              ),
            );
          }
          if (file.isText) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                utf8.decode(file.bytes, allowMalformed: true),
                style: AppText.body(14, height: 1.5),
              ),
            );
          }
          return _Unsupported(file: file, name: _name(file));
        },
      ),
    );
  }
}

class _Unsupported extends StatelessWidget {
  const _Unsupported({required this.file, required this.name, this.message});

  final OdooFile file;
  final String name;
  final String? message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            fileIcon(name, file.contentType),
            size: 56,
            color: AppColors.gold,
          ),
          const SizedBox(height: 12),
          Text(name, style: AppText.display(18), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(
            message ??
                tr(
                  'This file type cannot be shown in the app. Share it to open it in another app.',
                ),
            style: AppText.body(13, color: AppColors.muted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: () => Printing.sharePdf(
              bytes: Uint8List.fromList(file.bytes),
              filename: name,
            ),
            label: Text(tr('Share')),
          ),
        ],
      ),
    ),
  );
}

/// Files as tappable rows, each opens in the app.
class FilesList extends StatelessWidget {
  const FilesList({super.key, required this.files});

  final List<Attachment> files;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final file in files)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          elevation: 0,
          color: AppColors.cream,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: Icon(
              fileIcon(file.name, file.mimetype),
              color: AppColors.goldDark,
            ),
            title: Text(
              file.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.body(14, weight: FontWeight.w500),
            ),
            subtitle: file.source == null && file.size == null
                ? null
                : Text(
                    [
                      ?file.source,
                      if (file.size != null) _size(file.size!),
                    ].join(' · '),
                    style: AppText.body(12, color: AppColors.muted),
                  ),
            trailing: const Icon(Icons.visibility_outlined, size: 20),
            onTap: () => openAttachment(context, file),
          ),
        ),
    ],
  );

  static String _size(int bytes) => bytes > 1024 * 1024
      ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).ceil()} KB';
}

/// Every file of a record in its form: attachment fields and the files of
/// its lines (documents), with where each comes from.
List<Attachment> formFiles(FormValues values) {
  final layout = values.layout;
  final files = <Attachment>[];
  bool isFiles(Map<String, dynamic>? d) =>
      d != null && d['type'] == 'many2many' && d['relation'] == 'ir.attachment';
  for (final field in layout.allFields) {
    final description = layout.fields[field.name];
    final value = values.values[field.name];
    final label = field.label ?? '${description?['string'] ?? ''}';
    if (isFiles(description) && value is List<Choice>) {
      for (final c in value) {
        files.add(Attachment(id: c.id, name: c.name, source: label));
      }
    }
    if (description?['type'] == 'one2many' && value is List<FormLine>) {
      final sub = layout.subFields[description!['relation']] ?? const {};
      for (final line in value) {
        // the line's name: its first text column (the document's name)
        final lineName = line.values.entries
            .where((e) => sub[e.key]?['type'] == 'char' && e.value is String)
            .map((e) => e.value as String)
            .firstOrNull;
        for (final entry in line.values.entries) {
          if (!isFiles(sub[entry.key]) || entry.value is! List<Choice>) {
            continue;
          }
          for (final c in entry.value as List<Choice>) {
            files.add(
              Attachment(id: c.id, name: c.name, source: lineName ?? label),
            );
          }
        }
      }
    }
  }
  return files;
}

/// The files of a record: its form's files, then its chatter attachments.
class RecordFilesCard extends StatefulWidget {
  const RecordFilesCard({
    super.key,
    required this.model,
    required this.id,
    this.values,
  });

  final String model;
  final int id;
  final FormValues? values;

  @override
  State<RecordFilesCard> createState() => _RecordFilesCardState();
}

class _RecordFilesCardState extends State<RecordFilesCard> {
  // read once, not at every redraw of the page
  late final Future<List<Attachment>> _chatter = backendOf(context)
      .recordAttachments(widget.model, widget.id)
      .catchError((_) => <Attachment>[]);

  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    final fromForm = values == null ? const <Attachment>[] : formFiles(values);
    return FutureBuilder<List<Attachment>>(
      future: _chatter,
      builder: (context, snapshot) {
        final seen = <int>{};
        final files = [
          for (final f in [...fromForm, ...?snapshot.data])
            if (seen.add(f.id)) f,
        ];
        if (files.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SectionCard(
            title: tr('Documents & attachments · {count}', {
              'count': files.length,
            }),
            children: [FilesList(files: files)],
          ),
        );
      },
    );
  }
}
