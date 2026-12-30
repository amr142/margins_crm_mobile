import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/odoo/view_buttons.dart';
import '../../data/form_values.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'attachment_viewer.dart';
import 'record_form_screen.dart';
import 'record_view_screen.dart';

/// Runs a button of a record like the website (confirmation, then the
/// button), and shows what Odoo returns in the app. True when the record
/// may have changed.
Future<bool> runViewButton(
  BuildContext context, {
  required String model,
  required int id,
  required ViewButton button,
  Map<String, Object?> values = const {},
}) async {
  if (button.confirm != null) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(button.label),
        content: Text(button.confirm!),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('OK')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;
  }
  final backend = backendOf(context);
  Map<String, dynamic>? action;
  final ok = await runAction(
    context,
    () async => action = await backend.runButton(model, id, button, values),
  );
  if (!ok || !context.mounted) return false;
  return handleOdooAction(context, action, model: model, id: id);
}

/// Shows an action Odoo returned (a button, a wizard) in the app: wizards
/// as forms, records and lists in the app, reports as PDF, notifications.
Future<bool> handleOdooAction(
  BuildContext context,
  Map<String, dynamic>? action, {
  required String model,
  required int id,
}) async {
  if (action == null) return true;
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final title = '${action['name'] ?? ''}'.trim();
  switch (action['type']) {
    case 'ir.actions.act_window':
      final resModel = action['res_model'];
      if (resModel is! String) return true;
      final context0 = Map<String, dynamic>.from(
        action['context'] as Map? ?? const {},
      );
      if (action['target'] == 'new') {
        // a wizard: its form, its footer buttons
        final views = action['views'] as List? ?? const [];
        final formView = views.whereType<List>().firstWhere(
          (v) => v.length > 1 && v[1] == 'form',
          orElse: () => const [false, 'form'],
        );
        final result = await navigator.push<WizardResult>(
          MaterialPageRoute(
            builder: (_) => RecordFormScreen(
              model: resModel,
              title: title.isEmpty ? resModel : title,
              viewId: formView.first is num
                  ? (formView.first as num).toInt()
                  : null,
              context: context0,
              wizard: true,
            ),
          ),
        );
        if (result == null || !context.mounted) return false;
        return handleOdooAction(context, result.action, model: model, id: id);
      }
      final resId = action['res_id'];
      if (resId is num && resId > 0) {
        await navigator.push(
          MaterialPageRoute(
            builder: (_) => RecordViewScreen(
              model: resModel,
              id: resId.toInt(),
              title: title,
            ),
          ),
        );
        return true;
      }
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => RecordListScreen(action: action, title: title),
        ),
      );
      return true;
    case 'ir.actions.report':
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => ReportScreen(action: action, id: id, title: title),
        ),
      );
      return false;
    case 'ir.actions.act_url':
      final url = Uri.tryParse('${action['url']}');
      // files of Odoo open in the app (attachments, document previews)
      final single = url == null
          ? null
          : RegExp(r'^/web/(?:content|image)/(\d+)').firstMatch(url.path);
      if (single != null) {
        await navigator.push(
          MaterialPageRoute(
            builder: (_) => AttachmentViewerScreen(
              file: Attachment(
                id: int.parse(single.group(1)!),
                name: title.isEmpty ? tr('Document') : title,
              ),
            ),
          ),
        );
        return false;
      }
      final ids = url?.queryParameters['ids'];
      if (url != null &&
          ids != null &&
          url.path.contains('attachment') &&
          RegExp(r'^[\d,]+$').hasMatch(ids)) {
        final files = [
          for (final id in ids.split(','))
            if (id.isNotEmpty)
              Attachment(id: int.parse(id), name: '${tr('Document')} $id'),
        ];
        await navigator.push(
          MaterialPageRoute(builder: (_) => AttachmentsScreen(files: files)),
        );
        return false;
      }
      if (url != null) {
        final backend = backendOf(context);
        final absolute = url.hasScheme
            ? url
            : Uri.parse(backend.webUrl ?? '').resolveUri(url);
        await launchUrl(absolute, mode: LaunchMode.externalApplication);
      }
      return true;
    case 'ir.actions.client':
      final params = action['params'];
      final message = params is Map
          ? '${params['message'] ?? params['title'] ?? ''}'.trim()
          : '';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(message.isEmpty ? tr('Done') : message)),
        );
      return true;
    default:
      return true;
  }
}

/// The result of a wizard: the action Odoo returned after its button.
class WizardResult {
  const WizardResult(this.action);

  final Map<String, dynamic>? action;
}

/// A report of Odoo (Print buttons) as PDF: view, print, share.
class ReportScreen extends StatelessWidget {
  const ReportScreen({
    super.key,
    required this.action,
    required this.id,
    required this.title,
  });

  final Map<String, dynamic> action;
  final int id;
  final String title;

  @override
  Widget build(BuildContext context) {
    final backend = backendOf(context);
    final name = title.isEmpty ? tr('Document') : title;
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: PdfPreview(
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        pdfFileName: '${name.replaceAll(RegExp(r'[^\w-]+'), '_')}.pdf',
        loadingWidget: const CircularProgressIndicator(color: AppColors.gold),
        onError: (context, error) => Padding(
          padding: const EdgeInsets.all(24),
          child: Text(errorText(error), textAlign: TextAlign.center),
        ),
        build: (_) async {
          final bytes = await backend.reportPdf(action, id);
          return Uint8List.fromList(bytes);
        },
      ),
    );
  }
}

/// The records a smart button opens, like its list in Odoo.
class RecordListScreen extends StatelessWidget {
  const RecordListScreen({
    super.key,
    required this.action,
    required this.title,
  });

  final Map<String, dynamic> action;
  final String title;

  @override
  Widget build(BuildContext context) {
    final backend = backendOf(context);
    final model = '${action['res_model']}';
    return Scaffold(
      appBar: AppBar(title: Text(title.isEmpty ? model : title)),
      body: AsyncBody<List<Choice>>(
        future: backend.actionRecords(action),
        builder: (context, records) => records.isEmpty
            ? EmptyState(icon: Icons.inbox_outlined, title: tr('No record'))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                itemCount: records.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) => Material(
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.line),
                  ),
                  child: ListTile(
                    title: Text(records[index].name),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RecordViewScreen(
                          model: model,
                          id: records[index].id,
                          title: records[index].name,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// The values the buttons' python reads, for a record in its form.
Map<String, Object?> buttonValues(FormValues? values, int uid) =>
    values?.evalContext(uid) ?? {'uid': uid};
