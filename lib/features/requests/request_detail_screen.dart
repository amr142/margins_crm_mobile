import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/form_values.dart';
import '../../data/models.dart';
import '../../data/request_types.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../leads/lead_detail_screen.dart';
import '../units/unit_detail_screen.dart';
import '../../core/odoo/view_buttons.dart';
import '../forms/action_runner.dart';
import '../forms/attachment_viewer.dart';
import '../forms/form_widgets.dart';
import '../forms/record_activities.dart';
import '../forms/record_followers.dart';
import '../forms/record_view_screen.dart';
import '../forms/record_form_screen.dart';
import '../../state/recent_records.dart';
import '../calls/customer_calls_card.dart';
import 'requests_screen.dart';

class RequestDetailScreen extends StatefulWidget {
  const RequestDetailScreen({
    super.key,
    required this.model,
    required this.id,
    this.position,
    this.onPrevious,
    this.onNext,
    this.onActed,
    this.onChanged,
    this.changedBefore = false,
  });

  final String model;
  final int id;

  /// In a queue (RequestQueueScreen): its place, "3 of 9", and the moves.
  final (int, int)? position;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// After an action on the record: true when the queue moved on to the
  /// next record (this page is then replaced).
  final bool Function()? onActed;

  /// The record changed (saved, a button run): the list behind reloads.
  final VoidCallback? onChanged;

  /// An earlier record of the queue changed.
  final bool changedBefore;

  @override
  State<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends State<RequestDetailScreen> {
  late Future<RequestDetail> _detail;
  late bool _changed = widget.changedBefore;

  void _markChanged() {
    _changed = true;
    widget.onChanged?.call();
  }

  @override
  void initState() {
    super.initState();
    _detail = backendOf(context).request(widget.model, widget.id);
    _remember(_detail);
    readNotifications(context, widget.model, widget.id, _detail);
  }

  /// Puts the record on the "recently opened" list of the Apps tab.
  void _remember(Future<RequestDetail> detail) {
    final user = backendOf(context).user;
    detail.then((d) {
      final s = d.summary;
      if (s.number.isEmpty) return;
      RecentRecords.add(
        recentScope(user.id, user.login),
        RecentRecord(
          model: s.model,
          id: s.id,
          title: s.number,
          status: s.status,
          description: s.description,
        ),
      );
    }, onError: (_) {});
  }

  /// "Log note": a note for the staff in the record's chatter.
  Future<void> _addNote() async {
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      builder: (_) => const _NoteSheet(),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    final backend = backendOf(context);
    final ok = await runAction(
      context,
      () => backend.postNote(widget.model, widget.id, text.trim()),
      success: tr('Note logged'),
    );
    if (ok && mounted) _reload();
  }

  /// The record in its Odoo form view (null: the page shows its facts).
  late Future<FormValues?> _form = _loadForm();

  /// The user may change the record (write right) and its form exists.
  late final Future<bool> _canEdit = () async {
    final backend = backendOf(context);
    try {
      if (await backend.formLayout(widget.model) == null) return false;
      return await backend.canWrite(widget.model);
    } catch (_) {
      return false;
    }
  }();

  Future<FormValues?> _loadForm() async {
    final backend = backendOf(context);
    try {
      final layout = await backend.formLayout(widget.model);
      if (layout == null) return null;
      return FormValues(layout, id: widget.id)
        ..apply(await backend.formRead(layout, widget.id));
    } catch (_) {
      // the facts of the page are shown instead
      return null;
    }
  }

  /// A smart button or another header button of the form, run in the app.
  Future<void> _runButton(FormValues values, ViewButton button) async {
    final changed = await runViewButton(
      context,
      model: widget.model,
      id: widget.id,
      button: button,
      values: values.evalContext(backendOf(context).user.id),
    );
    if (changed && mounted) {
      _markChanged();
      _reload();
    }
  }

  Future<void> _edit(RequestSummary request) async {
    final saved = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => RecordFormScreen(
          model: request.model,
          id: request.id,
          title: requestTypeLabel(request.model).$1,
        ),
      ),
    );
    if (saved != null && mounted) {
      _markChanged();
      _reload();
    }
  }

  /// Bumped at each reload: the parts that load themselves load again.
  int _refreshes = 0;

  Future<void> _reload() async {
    setState(() {
      _detail = backendOf(context).request(widget.model, widget.id);
      _form = _loadForm();
      _refreshes++;
    });
    await _detail.then((_) {}, onError: (_) {});
  }

  Future<void> _act(RequestSummary request) async {
    // the user's turn first, then the other buttons Odoo shows him
    final steps = [
      ...request.turnSteps,
      ...request.steps.where((s) => !s.isTurn),
    ];
    var step = steps.first;
    if (request.steps.length > 1) {
      final picked = await showModalBottomSheet<ApprovalStep>(
        context: context,
        backgroundColor: AppColors.cream,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetHeader(title: tr('Take action'), subtitle: request.number),
                const SizedBox(height: 12),
                for (final s in steps) ...[
                  Material(
                    color: s.isTurn ? AppColors.goldSoft : AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: s.isTurn ? AppColors.gold : AppColors.line,
                      ),
                    ),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      leading: Icon(
                        s.isTurn
                            ? Icons.how_to_reg_outlined
                            : Icons.play_circle_outline_rounded,
                        color: s.isTurn ? AppColors.goldText : AppColors.muted,
                      ),
                      title: Text(
                        niceLabel(s.label),
                        style: AppText.body(15, weight: FontWeight.w600),
                      ),
                      subtitle: s.isTurn
                          ? Text(
                              tr('Your turn'),
                              style: AppText.body(
                                12,
                                color: AppColors.goldText,
                              ),
                            )
                          : null,
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.pop(context, s),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      );
      if (picked == null) return;
      step = picked;
    }
    if (!mounted) return;
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => ApprovalSheet(request: request, step: step),
    );
    if (done == true && mounted) {
      HapticFeedback.mediumImpact();
      _markChanged();
      // in a queue: on to the next record
      if (widget.onActed?.call() == true) return;
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final backend = backendOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        body: AsyncBody<RequestDetail>(
          future: _detail,
          onRetry: () => setState(() {
            _detail = backend.request(widget.model, widget.id);
          }),
          builder: (context, detail) {
            final request = detail.summary;
            final type = requestTypeLabel(request.model);
            final (bg, fg) = requestStatusColors(request.statusKey);
            return Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    color: AppColors.gold,
                    onRefresh: _reload,
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        Container(
                          color: AppColors.espresso,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            MediaQuery.paddingOf(context).top + 8,
                            16,
                            22,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  RoundIconButton(
                                    icon: Icons.arrow_back_rounded,
                                    tooltip: tr('Back'),
                                    dark: true,
                                    onPressed: () =>
                                        Navigator.of(context).pop(_changed),
                                  ),
                                  const SizedBox(width: 8),
                                  if (widget.position != null)
                                    _QueueNav(
                                      position: widget.position!,
                                      onPrevious: widget.onPrevious,
                                      onNext: widget.onNext,
                                    ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: StatusBadge(
                                        niceLabel(request.status),
                                        background: bg,
                                        foreground: fg,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Icon(
                                    requestIcon(type.$2),
                                    size: 16,
                                    color: AppColors.gold,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      type.$1.toUpperCase(),
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.label(
                                        color: AppColors.gold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              // a long press copies the number (to send it)
                              GestureDetector(
                                onLongPress: () {
                                  Clipboard.setData(
                                    ClipboardData(text: request.number),
                                  );
                                  HapticFeedback.selectionClick();
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        behavior: SnackBarBehavior.floating,
                                        content: Text(
                                          tr('{number} copied', {
                                            'number': request.number,
                                          }),
                                        ),
                                      ),
                                    );
                                },
                                child: Text(
                                  request.number,
                                  style: AppText.display(
                                    26,
                                    color: AppColors.cream,
                                  ),
                                ),
                              ),
                              if (request.description != null &&
                                  request.description != request.number) ...[
                                const SizedBox(height: 6),
                                // "4 × Pen; 1 × Paper" read from the left,
                                // also in Arabic
                                UserText(
                                  request.description!,
                                  besideTheApps: true,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.body(
                                    15,
                                    color: AppColors.cream.withValues(
                                      alpha: 0.85,
                                    ),
                                    height: 1.35,
                                  ),
                                ),
                              ],
                              if (request.amount != null) ...[
                                const SizedBox(height: 12),
                                Text(
                                  formatAmount(
                                    request.amount!,
                                    request.currency,
                                  ),
                                  style: AppText.display(
                                    30,
                                    color: AppColors.gold,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ],
                              if (request.requester != null ||
                                  request.customer != null ||
                                  request.date != null) ...[
                                const SizedBox(height: 14),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (request.customer != null)
                                      _HeaderChip(
                                        icon: Icons.person_outline_rounded,
                                        text: request.customer!,
                                      ),
                                    if (request.requester != null)
                                      _HeaderChip(
                                        icon: Icons.badge_outlined,
                                        text: request.requester!,
                                      ),
                                    if (request.date != null)
                                      _HeaderChip(
                                        icon: Icons.event_outlined,
                                        text: formatDay(request.date),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        FutureBuilder<FormValues?>(
                          future: _form,
                          builder: (context, snapshot) => snapshot.data == null
                              ? const SizedBox.shrink()
                              : Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    14,
                                    16,
                                    0,
                                  ),
                                  child: SmartButtonsBar(
                                    values: snapshot.data!,
                                    uid: backend.user.id,
                                    onPressed: (b) =>
                                        _runButton(snapshot.data!, b),
                                  ),
                                ),
                        ),
                        if (request.turnSteps.isNotEmpty ||
                            request.assignedToMe)
                          Container(
                            margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.goldSoft,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.gold),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.how_to_reg_outlined,
                                  color: AppColors.goldText,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    request.turnSteps.isEmpty
                                        ? tr('Assigned to you')
                                        : tr('Your action: {step}', {
                                            'step': niceLabel(
                                              request.turnSteps.first.label,
                                            ),
                                          }),
                                    style: AppText.body(
                                      14,
                                      color: AppColors.goldText,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  waitLabel(request.waitingDays),
                                  style: AppText.body(
                                    12,
                                    color: AppColors.goldText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (requestTypeOf(request.model)?.customerCalls ??
                                  false) ...[
                                CustomerCallsCard(
                                  key: ValueKey('calls-$_refreshes'),
                                  model: request.model,
                                  id: request.id,
                                  onLogged: _reload,
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (detail.leadId != null ||
                                  detail.unitId != null) ...[
                                Row(
                                  children: [
                                    if (detail.leadId != null)
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          icon: const Icon(
                                            Icons.person_outline_rounded,
                                            size: 18,
                                          ),
                                          onPressed: () => Navigator.of(context)
                                              .push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      LeadDetailScreen(
                                                        leadId: detail.leadId!,
                                                      ),
                                                ),
                                              ),
                                          label: Text(tr('Open lead')),
                                        ),
                                      ),
                                    if (detail.leadId != null &&
                                        detail.unitId != null)
                                      const SizedBox(width: 10),
                                    if (detail.unitId != null)
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          icon: const Icon(
                                            Icons.apartment_outlined,
                                            size: 18,
                                          ),
                                          onPressed: () => Navigator.of(context)
                                              .push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      UnitDetailScreen(
                                                        unitId: detail.unitId!,
                                                      ),
                                                ),
                                              ),
                                          label: Text(tr('Open unit')),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                              ],
                              // the record's own Odoo form, read-only;
                              // its facts when the app cannot draw the form
                              FutureBuilder<FormValues?>(
                                future: _form,
                                builder: (context, snapshot) {
                                  final values = snapshot.data;
                                  if (values != null) {
                                    // steps, then the files (the approver
                                    // reads them here, in the app), then
                                    // the form's groups and pages
                                    return FormDetailsView(
                                      values: values,
                                      uid: backend.user.id,
                                      afterStatusbar: RecordFilesCard(
                                        model: widget.model,
                                        id: widget.id,
                                        values: values,
                                      ),
                                    );
                                  }
                                  if (snapshot.connectionState ==
                                      ConnectionState.waiting) {
                                    return const Padding(
                                      padding: EdgeInsets.all(16),
                                      child: Center(
                                        child: CircularProgressIndicator(
                                          color: AppColors.gold,
                                        ),
                                      ),
                                    );
                                  }
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      RecordFilesCard(
                                        model: widget.model,
                                        id: widget.id,
                                      ),
                                      if (request.description != null) ...[
                                        SectionCard(
                                          title: tr('Description'),
                                          children: [
                                            UserText(
                                              request.description!,
                                              besideTheApps: true,
                                              style: AppText.body(
                                                14,
                                                height: 1.4,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 12),
                                      ],
                                      SectionCard(
                                        title: tr('Details'),
                                        children: [
                                          for (final (index, fact)
                                              in detail.facts.indexed)
                                            InfoRow(
                                              fact.$1,
                                              fact.$2,
                                              last:
                                                  index ==
                                                  detail.facts.length - 1,
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                    ],
                                  );
                                },
                              ),
                              RecordActivitiesCard(
                                key: ValueKey('activities-$_refreshes'),
                                model: widget.model,
                                id: widget.id,
                                onChanged: () {
                                  _markChanged();
                                  _reload();
                                },
                              ),
                              RecordFollowersCard(
                                key: ValueKey('followers-$_refreshes'),
                                model: widget.model,
                                id: widget.id,
                                onPosted: _reload,
                              ),
                              SectionCard(
                                title: tr('History'),
                                trailing: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.goldDark,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  icon: const Icon(
                                    Icons.edit_note_rounded,
                                    size: 18,
                                  ),
                                  onPressed: _addNote,
                                  label: Text(tr('Log note')),
                                ),
                                children: [
                                  if (detail.history.isEmpty)
                                    Text(
                                      tr('No history yet.'),
                                      style: AppText.body(
                                        13,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  for (final (index, entry)
                                      in detail.history.indexed)
                                    _HistoryTile(
                                      entry: entry,
                                      last: index == detail.history.length - 1,
                                    ),
                                ],
                              ),
                            ],
                          ),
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
                                  onPressed: () => _edit(request),
                                ),
                              ),
                      ),
                      IconButton.outlined(
                        tooltip: tr('Open in Odoo'),
                        icon: const Icon(Icons.open_in_new_rounded),
                        onPressed: () => openInOdoo(
                          context,
                          backend,
                          request.model,
                          request.id,
                        ),
                      ),
                      if (request.steps.isEmpty) const Spacer(),
                      FutureBuilder<FormValues?>(
                        future: _form,
                        builder: (context, snapshot) => snapshot.data == null
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  start: 10,
                                ),
                                child: IconButton.outlined(
                                  tooltip: tr('All actions'),
                                  icon: const Icon(Icons.more_horiz_rounded),
                                  onPressed: () async {
                                    final button = await pickHeaderButton(
                                      context,
                                      snapshot.data!,
                                      backend.user.id,
                                      except: {
                                        for (final s in request.steps)
                                          s.method ?? s.action ?? '',
                                      },
                                    );
                                    if (button != null && mounted) {
                                      _runButton(snapshot.data!, button);
                                    }
                                  },
                                ),
                              ),
                      ),
                      if (request.steps.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            icon: const Icon(Icons.task_alt_rounded, size: 18),
                            onPressed: () => _act(request),
                            label: Text(tr('Take action')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.entry, required this.last});

  final TimelineEntry entry;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final color = entry.kind == TimelineKind.stage
        ? AppColors.blue
        : AppColors.gold;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 16,
            child: Column(
              children: [
                const SizedBox(height: 5),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!last)
                  Expanded(child: Container(width: 2, color: AppColors.line)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          entry.title,
                          style: AppText.body(14, weight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatShortDay(entry.when),
                        style: AppText.body(12, color: AppColors.muted),
                      ),
                    ],
                  ),
                  if (entry.note != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      // in the direction it was written in
                      child: UserText(
                        entry.note!,
                        style: AppText.body(13, color: AppColors.muted),
                      ),
                    ),
                  if (entry.user != null && entry.kind == TimelineKind.stage)
                    Text(
                      entry.user!,
                      style: AppText.body(12, color: AppColors.muted),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The role's comment wizard of Odoo: approve, reject, send back or cancel, with a comment.
class ApprovalSheet extends StatefulWidget {
  const ApprovalSheet({super.key, required this.request, required this.step});

  final RequestSummary request;
  final ApprovalStep step;

  @override
  State<ApprovalSheet> createState() => _ApprovalSheetState();
}

class _ApprovalSheetState extends State<ApprovalSheet> {
  late final Future<ApprovalForm> _form = backendOf(context)
      .approvalForm(widget.request.model, widget.request.id, widget.step);
  final _comment = TextEditingController();
  String? _action;
  String? _sendBackTo;
  String? _commentError;

  /// Why Odoo refused (somebody else decided, no right...).
  String? _refused;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  static String actionLabel(String key, String fallback) => switch (key) {
    'approve' => tr('Approve'),
    'reject' => tr('Reject'),
    'send_back' => tr('Send back'),
    'cancel' => tr('Cancel request'),
    _ => tr(fallback),
  };

  Future<void> _submit(ApprovalForm form) async {
    final action = _action ?? '';
    if (form.needsComment(_action) && _comment.text.trim().isEmpty) {
      // shown under the field: a snack bar would cover the button of the sheet
      setState(() => _commentError = tr('Write a comment.'));
      return;
    }
    setState(() => _refused = null);
    final backend = backendOf(context);
    if (form.direct) {
      // a button of the record: run once, what it opens shows in the app
      // (the sheet already showed its confirmation)
      final changed = await runViewButton(
        context,
        model: widget.request.model,
        id: widget.request.id,
        button: ViewButton(
          name: form.methods['']!,
          type: 'object',
          label: widget.step.label,
        ),
      );
      if (mounted) Navigator.pop(context, changed);
      return;
    }
    final ok = await runAction(
      context,
      () => backend.runApproval(
        widget.request.model,
        widget.request.id,
        form,
        actionType: action,
        comment: _comment.text.trim(),
        sendBackTo: action == 'send_back' ? _sendBackTo : null,
      ),
      success: tr('Done'),
      onError: (message) => setState(() => _refused = message),
    );
    if (!ok || !mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: AsyncBody<ApprovalForm>(
            future: _form,
            builder: (context, form) {
              if (form.needsOdoo) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SheetHeader(
                      title: niceLabel(widget.step.label),
                      subtitle: widget.request.number,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr('This step has a form of its own: fill it in.'),
                      style: AppText.body(14, height: 1.4),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      icon: const Icon(Icons.edit_note_rounded, size: 18),
                      onPressed: () async {
                        final changed = await runViewButton(
                          context,
                          model: widget.request.model,
                          id: widget.request.id,
                          button: ViewButton(
                            name: widget.step.action!,
                            type: 'action',
                            label: widget.step.label,
                          ),
                        );
                        if (context.mounted) Navigator.pop(context, changed);
                      },
                      label: Text(tr('Open the form')),
                    ),
                  ],
                );
              }
              _action ??= form.actionTypes.isEmpty
                  ? ''
                  : form.actionTypes.first.value;
              _sendBackTo ??= form.sendBackOptions.isEmpty
                  ? null
                  : form.sendBackOptions.first.value;
              final danger = _action == 'reject' || _action == 'cancel';
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetHeader(
                    title: niceLabel(widget.step.label),
                    subtitle: widget.request.number,
                  ),
                  const SizedBox(height: 16),
                  if (form.actionTypes.isNotEmpty) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final option in form.actionTypes)
                          Pill(
                            label: actionLabel(option.value, option.label),
                            selected: _action == option.value,
                            onTap: () => setState(() {
                              _action = option.value;
                              _commentError = null;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (_action == 'send_back' &&
                      form.sendBackOptions.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      initialValue: _sendBackTo,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: tr('Send back to'),
                      ),
                      items: [
                        for (final option in form.sendBackOptions)
                          DropdownMenuItem(
                            value: option.value,
                            child: Text(niceLabel(option.label)),
                          ),
                      ],
                      onChanged: (value) => setState(() => _sendBackTo = value),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (form.direct)
                    Text(
                      form.confirm ??
                          tr('Confirm "{step}" on this request?', {
                            'step': niceLabel(widget.step.label),
                          }),
                      style: AppText.body(14, height: 1.4),
                    ),
                  if (form.commentField != null)
                    TextField(
                      controller: _comment,
                      onChanged: (_) {
                        if (_commentError != null) {
                          setState(() => _commentError = null);
                        }
                      },
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: form.needsComment(_action)
                            ? tr('Comment (required)')
                            : tr('Comment'),
                        errorText: _commentError,
                        fillColor: AppColors.surface,
                      ),
                    ),
                  if (_refused != null)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.redSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _refused!,
                        style: AppText.body(13.5, color: AppColors.red),
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    style: danger
                        ? FilledButton.styleFrom(backgroundColor: AppColors.red)
                        : null,
                    onPressed: () => _submit(form),
                    child: Text(
                      form.actionTypes.isEmpty
                          ? (form.direct
                                ? niceLabel(widget.step.label)
                                : tr('Confirm'))
                          : actionLabel(
                              _action!,
                              form.actionTypes
                                  .firstWhere((o) => o.value == _action)
                                  .label,
                            ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Who and when, under the number on the dark header.
class _HeaderChip extends StatelessWidget {
  const _HeaderChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.cream.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.cream.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.gold),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.body(12.5, color: AppColors.cream),
            ),
          ),
        ],
      ),
    );
  }
}

/// Writes the text of a note; pops it, or null.
class _NoteSheet extends StatefulWidget {
  const _NoteSheet();

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: tr('Log note'),
                subtitle: tr(
                  'Visible to the staff in Odoo, nobody is notified.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                autofocus: true,
                minLines: 3,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: tr('Write a note'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                icon: const Icon(Icons.send_rounded, size: 18),
                onPressed: _text.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(context, _text.text),
                label: Text(tr('Log note')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "‹ 3 / 9 ›" on the header: the records of the list, one after the other.
class _QueueNav extends StatelessWidget {
  const _QueueNav({required this.position, this.onPrevious, this.onNext});

  final (int, int) position;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final (index, total) = position;
    Widget arrow(IconData icon, String tooltip, VoidCallback? onPressed) =>
        IconButton(
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          onPressed: onPressed,
          color: AppColors.cream,
          disabledColor: AppColors.cream.withValues(alpha: 0.25),
          icon: Icon(icon),
        );
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cream.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.cream.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          arrow(Icons.chevron_left_rounded, tr('Previous'), onPrevious),
          Text(
            '${index + 1} / $total',
            style: AppText.body(
              13,
              color: AppColors.cream,
              weight: FontWeight.w600,
            ),
          ),
          arrow(Icons.chevron_right_rounded, tr('Next'), onNext),
        ],
      ),
    );
  }
}

/// The records of a list one after the other, like the pager of an Odoo
/// form: previous / next, and after an action the next one comes up (the
/// approver goes through his inbox without going back to the list).
class RequestQueueScreen extends StatefulWidget {
  const RequestQueueScreen({
    super.key,
    required this.queue,
    required this.index,
  });

  final List<RequestSummary> queue;
  final int index;

  /// The page of [request]: in the queue of [list] when it is there.
  static Widget of(RequestSummary request, List<RequestSummary> list) {
    final index = list.indexWhere(
      (r) => r.model == request.model && r.id == request.id,
    );
    if (index < 0 || list.length < 2) {
      return RequestDetailScreen(model: request.model, id: request.id);
    }
    return RequestQueueScreen(queue: list, index: index);
  }

  @override
  State<RequestQueueScreen> createState() => _RequestQueueScreenState();
}

class _RequestQueueScreenState extends State<RequestQueueScreen> {
  late int _index = widget.index;
  bool _changed = false;

  void _go(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    final queue = widget.queue;
    final request = queue[_index];
    return RequestDetailScreen(
      key: ValueKey('${request.model}/${request.id}'),
      model: request.model,
      id: request.id,
      position: (_index, queue.length),
      changedBefore: _changed,
      onChanged: () => _changed = true,
      onPrevious: _index > 0 ? () => _go(_index - 1) : null,
      onNext: _index < queue.length - 1 ? () => _go(_index + 1) : null,
      onActed: () {
        _changed = true;
        if (_index >= queue.length - 1) return false;
        _go(_index + 1);
        return true;
      },
    );
  }
}
