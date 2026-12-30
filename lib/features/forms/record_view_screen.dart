import 'package:flutter/material.dart';

import '../../core/odoo/view_buttons.dart';
import '../../data/form_values.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'action_runner.dart';
import 'attachment_viewer.dart';
import 'form_widgets.dart';
import 'record_activities.dart';
import 'record_followers.dart';
import 'record_form_screen.dart';

/// Icons of Odoo's smart buttons (Font Awesome names).
IconData smartButtonIcon(String? fa) => switch (fa?.replaceFirst('fa-', '')) {
  'list' || 'list-ul' || 'list-alt' || 'bars' => Icons.list_alt_rounded,
  'file' ||
  'file-text' ||
  'file-text-o' ||
  'files-o' => Icons.description_outlined,
  'paperclip' => Icons.attach_file_rounded,
  'money' || 'dollar' || 'usd' || 'credit-card' => Icons.payments_outlined,
  'calendar' => Icons.event_outlined,
  'user' || 'users' => Icons.people_outline_rounded,
  'home' || 'building' || 'building-o' => Icons.home_work_outlined,
  'history' || 'clock-o' => Icons.history_rounded,
  'star' => Icons.star_outline_rounded,
  'check' || 'check-square-o' => Icons.task_alt_rounded,
  'envelope' || 'envelope-o' => Icons.mail_outline_rounded,
  'phone' => Icons.phone_outlined,
  'pencil-square-o' || 'edit' => Icons.edit_note_rounded,
  'share-alt' || 'share' => Icons.share_outlined,
  _ => Icons.open_in_new_rounded,
};

/// The smart buttons of a form (oe_button_box) the user sees, with counts.
class SmartButtonsBar extends StatelessWidget {
  const SmartButtonsBar({
    super.key,
    required this.values,
    required this.uid,
    required this.onPressed,
  });

  final FormValues values;
  final int uid;
  final ValueChanged<ViewButton> onPressed;

  @override
  Widget build(BuildContext context) {
    final context0 = values.evalContext(uid);
    final buttons = [
      for (final b in values.layout.buttons)
        if (b.inButtonBox && b.visibleFor(context0)) b,
    ];
    if (buttons.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: buttons.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final b = buttons[index];
          final count = b.countField == null
              ? null
              : values.values[b.countField];
          return Material(
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: AppColors.line),
            ),
            child: InkWell(
              onTap: () => onPressed(b),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      smartButtonIcon(b.icon),
                      color: AppColors.goldDark,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (count is num)
                          Text(
                            count == count.roundToDouble()
                                ? count.toStringAsFixed(0)
                                : count.toStringAsFixed(2),
                            style: AppText.display(16, weight: FontWeight.w600),
                          ),
                        Text(
                          b.label,
                          style: AppText.body(12, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Every header button of the form the user sees on the record (approvals,
/// prints, e-mails...), to run one.
Future<ViewButton?> pickHeaderButton(
  BuildContext context,
  FormValues values,
  int uid, {
  Set<String> except = const {},
}) {
  final context0 = values.evalContext(uid);
  final buttons = [
    for (final b in values.layout.buttons)
      if (b.inHeader && !except.contains(b.name) && b.visibleFor(context0)) b,
  ];
  return showModalBottomSheet<ViewButton>(
    context: context,
    backgroundColor: AppColors.cream,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(title: tr('All actions')),
            const SizedBox(height: 6),
            if (buttons.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tr('No other action for you on this record.'),
                  style: AppText.body(14, color: AppColors.muted),
                ),
              ),
            for (final b in buttons)
              ListTile(
                leading: Icon(
                  RegExp(
                        r'print|report',
                        caseSensitive: false,
                      ).hasMatch('${b.name} ${b.label}')
                      ? Icons.print_outlined
                      : RegExp(
                          r'mail|whatsapp',
                          caseSensitive: false,
                        ).hasMatch('${b.name} ${b.label}')
                      ? Icons.send_outlined
                      : Icons.play_circle_outline_rounded,
                  color: AppColors.goldDark,
                ),
                title: Text(b.label),
                onTap: () => Navigator.pop(context, b),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Any record in its Odoo form, read-only, with its smart buttons and
/// actions (records opened from smart buttons, buttons of other models).
class RecordViewScreen extends StatefulWidget {
  const RecordViewScreen({
    super.key,
    required this.model,
    required this.id,
    this.title = '',
  });

  final String model;
  final int id;
  final String title;

  @override
  State<RecordViewScreen> createState() => _RecordViewScreenState();
}

class _RecordViewScreenState extends State<RecordViewScreen> {
  late Future<FormValues?> _values = _load();
  late final Future<bool> _canEdit = backendOf(context)
      .canWrite(widget.model)
      .catchError((_) => false);

  Future<FormValues?> _load() async {
    final backend = backendOf(context);
    final layout = await backend.formLayout(widget.model);
    if (layout == null) return null;
    return FormValues(layout, id: widget.id)
      ..apply(await backend.formRead(layout, widget.id));
  }

  @override
  void initState() {
    super.initState();
    readNotifications(context, widget.model, widget.id, _values);
  }

  /// Bumped at each reload: the parts that load themselves load again.
  int _refreshes = 0;

  void _reload() => setState(() {
    _values = _load();
    _refreshes++;
  });

  Future<void> _run(FormValues values, ViewButton button) async {
    final uid = backendOf(context).user.id;
    final changed = await runViewButton(
      context,
      model: widget.model,
      id: widget.id,
      button: button,
      values: values.evalContext(uid),
    );
    if (changed && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final uid = backendOf(context).user.id;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title.isEmpty ? '#${widget.id}' : widget.title),
      ),
      body: AsyncBody<FormValues?>(
        future: _values,
        onRetry: _reload,
        builder: (context, values) {
          if (values == null) {
            return EmptyState(
              icon: Icons.visibility_off_outlined,
              title: tr('This form is not available in the app'),
              message: tr('Your account has no form view for it in Odoo.'),
            );
          }
          final title = values.layout.sections
              .where((s) => s.isTitle)
              .expand((s) => s.items)
              .map(
                (f) => displayValue(
                  values.layout.fields[f.name] ?? const {},
                  values.values[f.name],
                ),
              )
              .whereType<String>()
              .firstOrNull;
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.gold,
                  onRefresh: () async => _reload(),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      if (title != null) ...[
                        Text(title, style: AppText.display(24)),
                        const SizedBox(height: 10),
                      ],
                      SmartButtonsBar(
                        values: values,
                        uid: uid,
                        onPressed: (b) => _run(values, b),
                      ),
                      const SizedBox(height: 12),
                      FormDetailsView(
                        values: values,
                        uid: uid,
                        afterStatusbar: RecordFilesCard(
                          model: widget.model,
                          id: widget.id,
                          values: values,
                        ),
                      ),
                      RecordActivitiesCard(
                        key: ValueKey('activities-$_refreshes'),
                        model: widget.model,
                        id: widget.id,
                      ),
                      RecordFollowersCard(
                        key: ValueKey('followers-$_refreshes'),
                        model: widget.model,
                        id: widget.id,
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  12 + MediaQuery.paddingOf(context).bottom,
                ),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.line)),
                ),
                child: Row(
                  children: [
                    FutureBuilder<bool>(
                      future: _canEdit,
                      builder: (context, snapshot) => snapshot.data != true
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: 10,
                              ),
                              child: IconButton.outlined(
                                tooltip: tr('Edit'),
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () async {
                                  final saved = await Navigator.of(context)
                                      .push<int>(
                                        MaterialPageRoute(
                                          builder: (_) => RecordFormScreen(
                                            model: widget.model,
                                            id: widget.id,
                                            title: widget.title,
                                          ),
                                        ),
                                      );
                                  if (saved != null && mounted) _reload();
                                },
                              ),
                            ),
                    ),
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.bolt_rounded),
                        onPressed: () async {
                          final button = await pickHeaderButton(
                            context,
                            values,
                            uid,
                          );
                          if (button != null && mounted) _run(values, button);
                        },
                        label: Text(tr('Actions')),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
